#if DEBUG
import AppKit
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// What a window really shows. Every other picture of the tests comes from `cacheDisplay`, which asks each view to draw
/// itself once more. That hides a layer that AppKit has filled with an old or a cut image, and it is not how macOS
/// smooths letters.
@MainActor
enum WindowPicture {
    /// Only this window of this process, never the desktop, so macOS asks for no permission.
    static func of(_ window: NSWindow) throws -> NSBitmapImageRep {
        window.displayIfNeeded()
        CATransaction.flush()
        PictureCostTests.pause(0.1)
        typealias Make = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        // Newer SDKs no longer offer the function, and its successor asks for the right to record the screen.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Make.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 | 1 << 4)?.takeRetainedValue(),
              image.width > 100, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw XCTSkip("This machine has no window server to ask") }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
    }

    /// Below all windows of the user, and gone after the test.
    static func show(_ view: some View, size: CGSize = CGSize(width: 420, height: 788), isDark: Bool = false) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view.environment(\.colorScheme, isDark ? .dark : .light))
        window.setContentSize(size)
        if let screen = NSScreen.screens.first?.frame { window.setFrameOrigin(NSPoint(x: screen.midX, y: screen.midY - size.height / 2)) }
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.orderFrontRegardless()
        return window
    }

    static func close(_ window: NSWindow) {
        window.contentView = nil
        window.close()
    }
}

/// The checks that would have caught the faults of `docs/handoffs/10-bug-hunt.md`, section 4.
@MainActor
final class CutawayWindowTests: XCTestCase {
    private static let cpu = PanelDestination.category(.cpu)
    /// Core Graphics decides once in a process how it draws letters, with the first text.
    /// So only a run of nothing but this class can look at the letters.
    private static let isAlone = ProcessInfo.processInfo.arguments.contains { argument in
        argument.contains("CutawayWindowTests") && argument.split(separator: ",").allSatisfy { $0.contains("CutawayWindowTests") }
    }

    override class func setUp() {
        super.setUp()
        if isAlone { MainActor.assumeIsolated { Cutaway.drawLettersAsOnTheBoards() } }
    }

    // MARK: - Torn cards (1)

    private static func apps(_ count: Int) -> [AppUsage] {
        let board = CutawayAppTests.boardApps(at: Date())
        return (0..<count).map { index in
            let app = board[index % board.count]
            let part = AppUsage.Part(
                pid: Int32(4_000 + index), name: "App \(index)", startDate: nil, cpuPercent: Double(200 - index), memoryBytes: app.memoryBytes,
                diskReadBytesPerSec: 0, diskWriteBytesPerSec: 0, energyWatts: 0.5, gpuPercent: 0)
            return AppUsage(id: "app-\(index)", name: "App \(index)", mainPID: part.pid, owner: app.owner, parts: [part])
        }
    }

    /// Every view that gives its layer an image of its own still has that image, and AppKit has added none.
    private func checkLayers(_ window: NSWindow, _ what: String, line: UInt = #line) {
        let views = DrawingGallery.views(NSView.self, in: window.contentView).filter { $0.layerContentsRedrawPolicy == .never }
        XCTAssertGreaterThan(views.count, 2, "\(what): cards, pictures", line: line)
        for view in views where !view.isHiddenOrHasHiddenAncestor && !view.bounds.isEmpty {
            XCTAssertTrue(view.wantsUpdateLayer, "\(what): AppKit may draw into \(type(of: view))", line: line)
            guard let contents = view.layer?.contents else { continue }
            XCTAssertEqual(CFGetTypeID(contents as CFTypeRef), CGImage.typeID, "\(what): \(type(of: view)) shows a picture by AppKit", line: line)
        }
    }

    /// The largest step between two neighbours along a line down the left edge of the cards, where nothing is written.
    private func largestStep(_ window: NSWindow, x: CGFloat, from top: CGFloat, to bottom: CGFloat) throws -> Int {
        let picture = try WindowPicture.of(window), scale = CGFloat(picture.pixelsWide) / window.frame.width
        let data = try XCTUnwrap(picture.bitmapData), bytes = picture.bitsPerPixel / 8
        func level(_ y: CGFloat) -> Int {
            let at = Int(y * scale) * picture.bytesPerRow + Int(x * scale) * bytes
            return Int(data[at]) + Int(data[at + 1]) + Int(data[at + 2])
        }
        return stride(from: top, to: bottom, by: 1).map { abs(level($0 + 1) - level($0)) }.max() ?? 0
    }

    func testCardsStayWholeWhenTheListGrowsAndScrolls() throws {
        for isDark in [false, true] {
            let driver = CutawayPanelTests.board(hasApps: false)
            driver.coordinator.updateProcessesForTesting(ProcessSample(apps: Self.apps(4)))
            let window = WindowPicture.show(CutawayShellTests.panel(Self.cpu, driver, tab: .apps), isDark: isDark)
            defer { WindowPicture.close(window) }
            try CutawayMatrixTests.settle(window)
            checkLayers(window, "4 apps")
            XCTAssertLessThan(try largestStep(window, x: 19, from: 250, to: 340), 24, "4 apps, dark \(isDark)")

            driver.coordinator.updateProcessesForTesting(ProcessSample(apps: Self.apps(40)))
            PictureCostTests.pause(0.4)
            checkLayers(window, "40 apps")
            XCTAssertLessThan(try largestStep(window, x: 19, from: 250, to: 705), 24, "40 apps: the card is torn, dark \(isDark)")

            let scroll = try XCTUnwrap(DrawingGallery.views(NSScrollView.self, in: window.contentView).max { $0.frame.height < $1.frame.height })
            XCTAssertGreaterThan(scroll.documentView?.frame.height ?? 0, 1_000, "The list has grown")
            scroll.contentView.scroll(to: CGPoint(x: 0, y: 500))
            scroll.reflectScrolledClipView(scroll.contentView)
            PictureCostTests.pause(0.3)
            checkLayers(window, "40 apps, scrolled")
            XCTAssertLessThan(try largestStep(window, x: 19, from: 175, to: 705), 24, "40 apps, scrolled: the card is torn, dark \(isDark)")
        }
    }

    // MARK: - Heavy text (4)

    /// Without the fix a white letter fills 42% more than a black one.
    func testLightLettersAreNotThickened() throws {
        guard Self.isAlone else { throw XCTSkip("Another test has drawn text before") }
        XCTAssertNil(CFPreferencesCopyAppValue("AppleFontSmoothing" as CFString, kCFPreferencesCurrentApplication), "Nothing stays behind")
        XCTAssertEqual(Cutaway.letterInk(white: true) / Cutaway.letterInk(white: false), 1, accuracy: 0.05)
    }

    /// The same in a window: both texts are the same, in the colours of light and of dark mode.
    func testLettersOfAWindowAreNotThickened() throws {
        guard Self.isAlone else { throw XCTSkip("Another test has drawn text before") }
        func ink(text: Color, ground: Color) throws -> Double {
            let size = CGSize(width: 240, height: 40)
            let window = WindowPicture.show(
                Text("Efficiency cores carry most of it").font(.system(size: 13)).foregroundStyle(text)
                    .frame(width: size.width, height: size.height).background(ground), size: size)
            defer { WindowPicture.close(window) }
            let picture = try WindowPicture.of(window), data = try XCTUnwrap(picture.bitmapData), bytes = picture.bitsPerPixel / 8
            let empty = Double(data[2 * picture.bytesPerRow + 2 * bytes]), full = ground == .black ? 255.0 : 0
            var sum = 0.0
            for y in 0..<picture.pixelsHigh { for x in 0..<picture.pixelsWide { sum += abs(Double(data[y * picture.bytesPerRow + x * bytes]) - empty) } }
            return sum / abs(full - empty)
        }
        XCTAssertEqual(try ink(text: .white, ground: .black) / ink(text: .black, ground: .white), 1, accuracy: 0.15)
    }

    // MARK: - Cut values (3, 19)

    /// The widest text that each column of the app tables can show, from nothing to the most that a Mac can do.
    func testTheLongestValueOfEveryColumnFits() {
        func values(_ reading: AppReading) -> [Double] {
            switch reading {
            case .cpu: return [0, 0.04, 0.8, 7, 88, 888, 2_888, 3_200]
            case .graphics: return [0, 0.04, 0.8, 8, 88, 100]
            case .memory: return [0, 500, 88 * 1_048_576, 0.1 * 1_073_741_824, 88.8 * 1_073_741_824, 512 * 1_073_741_824]
            case .disk: return [0, 10, 40_000, 880_000, 8_800_000, 88_000_000, 888_000_000, 8_888_000_000]
            case .processorPower: return [0, 0.001, 0.004, 0.01, 0.88, 8.8, 88.8, 288]
            }
        }
        for column in AppColumns.all {
            for standard in Units.ByteUnitStandard.allCases {
                for value in values(column.reading) {
                    let text = AppText.value(value, of: column.reading, standard: standard, width: .column)
                    // A value may become 8% narrower before it is cut.
                    XCTAssertLessThanOrEqual(
                        Cutaway.Typography.smallNumberStrong.width(of: text) * 0.92, column.width - AppColumns.inset, "\(column.title): \(text)")
                }
            }
        }
        for reading in OverviewApps.columns {
            for standard in Units.ByteUnitStandard.allCases {
                for value in values(reading) {
                    let text = OverviewApps.text(value, of: reading, standard: standard)
                    // A cell may become 15% narrower before it is cut.
                    XCTAssertLessThanOrEqual(
                        Cutaway.Typography.overviewCellStrong.width(of: text) * 0.85, Cutaway.OverviewTable.column, "Overview, \(reading): \(text)")
                }
            }
        }
    }

    // MARK: - Fans (5, 6)

    /// Fans like those of the owner's Mac, and others: no name or limit may touch the line, its glow, or another text.
    func testNoTextOfTheFanPictureTouchesTheLine() {
        typealias Reading = FanPictureReading
        let stage = PictureStage.full(.category(.fan))
        for range in [2_317...7_826, 1_350...5_900, 1_200...7_200, 0...4_000] {
            for rest in [0.0, 0.1, 0.3, 0.5] {
                for (scale, seen) in [(0.5, 40...98), (0.7, 40...98), (1, 40...98), (1, 52...68), (1, nil)] as [(CGFloat, ClosedRange<Double>?)] {
                    let low = Double(range.lowerBound), width = Double(range.upperBound - range.lowerBound)
                    let speed: (Double) -> Double = { heat in low + width * (rest + (1 - rest) / (1 + exp(-(heat - 88) / 5))) }
                    let reading = Reading.learned([Reading.fan("Fan", Int(speed(70)), range)], at: 70, seen: seen, speed: speed)
                    let layout = FanLayout(stage.low(scale), reading.plot), what = "\(range), from \(rest), at \(scale), seen \(String(describing: seen))"
                    var texts: [CGRect] = []
                    for zone in FanNoiseZone.allCases {
                        let name = Cutaway.Typography.smallMedium.width(of: zone.title)
                        if let place = layout.free(zone, width: name, isLeading: true, plot: reading.plot) { texts.append(place) }
                        guard zone != .loud else { continue }
                        let limit = Cutaway.Typography.smallNumber.width(of: FanPictureReading.limit(zone == .quiet ? reading.plot.audible : reading.plot.loud))
                        if let place = layout.free(zone, width: limit, isLeading: false, plot: reading.plot) { texts.append(place) }
                    }
                    for (index, text) in texts.enumerated() {
                        for other in texts.dropFirst(index + 1) {
                            XCTAssertLessThan(text.intersection(other).height, 2, "\(what): \(text) lies on \(other)")
                        }
                        for x in stride(from: text.minX, through: text.maxX, by: 2) {
                            let celsius = FanPlot.axis.lowerBound + Double((x - FanLayout.left) / FanLayout.width) * (FanPlot.axis.upperBound - FanPlot.axis.lowerBound)
                            guard let speed = reading.plot.speed(at: celsius) else { continue }
                            let y = layout.y(share: reading.plot.height(rpm: speed.rpm))
                            XCTAssertFalse(y > text.minY && y < text.maxY, "\(what): the line runs through \(text)")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Contradictions (7, 8, 10, 13)

    private func words(_ destination: PanelDestination, _ driver: InstrumentGalleryTelemetryDriver) async throws -> [String] {
        try await CutawayPanelTests.spoken(CutawayShellTests.panel(destination, driver), destination)
    }

    /// The percentage, or else the first number, in the first sentence that starts with a text.
    private func number(after start: String, in words: [String], line: UInt = #line) throws -> Double {
        let found = try XCTUnwrap(words.first { $0.hasPrefix(start) }, "\(start) in \(words)", line: line)
        // "Xcode, 14 processes, 182%, 91 more than a minute ago"
        let sentence = found.components(separatedBy: ", ").first { $0.hasSuffix("%") }.map { start + $0 } ?? found
        let digits = sentence.dropFirst(start.count).drop { !$0.isNumber }.prefix { $0.isNumber || $0 == "." }
        return try XCTUnwrap(Double(digits.hasSuffix(".") ? String(digits.dropLast()) : String(digits)), sentence, line: line)
    }

    func testThePartsOfAPanelSayTheSame() async throws {
        // CPU: the apps add up to the headline, and the app of the sentence is the first row.
        let cpu = try await words(Self.cpu, CutawayPanelTests.board())
        let rows = try ["Xcode, ", "WindowServer, ", "Safari, ", "Everything else, "].map { try number(after: $0, in: cpu) }
        let headline = try number(after: "CPU, ", in: cpu)
        XCTAssertEqual(rows.reduce(0, +) / Double(CutawayPanelTests.boardCores.count), headline, accuracy: 1.5, "\(cpu)")
        XCTAssertEqual(rows.dropLast(), rows.dropLast().sorted(by: >)[...], "Largest first")
        XCTAssertTrue(cpu.contains { $0.hasPrefix("CPU, ") && $0.contains("Xcode") }, "\(cpu)")

        // Memory: the blocks add up to their heading.
        let memory = try await words(.category(.memory), MemoryGPUPanelTests.board())
        let blocks = try ["Xcode, ", "Safari, ", "Figma, ", "Slack, ", "Others, "].map { try number(after: $0, in: memory) }
        XCTAssertEqual(blocks.reduce(0, +), try number(after: "Apps, ", in: memory), accuracy: 0.25, "\(memory)")

        // Battery: the watts of the headline are those of the card below it, and its parts add up to them.
        let power = try await words(.category(.power), BatteryPanelTests.board(.battery))
        let total = try XCTUnwrap(power.first { $0.hasSuffix(" W in all") }.flatMap { Double($0.dropLast(" W in all".count)) }, "\(power)")
        let shown = try XCTUnwrap(power.first { $0.contains("What your Mac is using") }, "\(power)")
        XCTAssertTrue(shown.contains("\(total)"), "\(shown) and \(total)")
        let parts = try ["CPU, ", "GPU, ", "Screen and the rest, "].map { start in
            try XCTUnwrap(power.first { $0.hasPrefix(start) && $0.hasSuffix(" W") }.flatMap { Double($0.dropFirst(start.count).dropLast(2)) }, "\(start) in \(power)")
        }
        XCTAssertEqual(parts.reduce(0, +), total, accuracy: 0.11)
    }

    // MARK: - Offsets (23 to 33)

    /// The places of the texts, each one and not an average over the picture.
    @available(macOS 15, *)
    func testEveryTextIsWhereTheBoardHasIt() throws {
        var checked = 0
        for page in BoardTexts.pages {
            let category = MetricCategory.allCases.first { "\($0)" == page.category }
            let tab = try XCTUnwrap(PopoverTab.allCases.first { "\($0)" == page.tab })
            let audit = TextAudit(
                CutawayShellTests.panel(category.map { .category($0) } ?? .overview, Self.board(page.name), tab: tab),
                size: CGSize(width: 420, height: 788), isDark: false)
            defer { audit.close() }
            try CutawayMatrixTests.settle(audit.window)
            PictureCostTests.pause(0.2)
            let found = try audit.texts()
            var moved: [String] = [], unseen: [String] = []
            for line in page.texts.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 3)
                let left = try XCTUnwrap(Double(parts[0])), right = try XCTUnwrap(Double(parts[1])), baseline = try XCTUnwrap(Double(parts[2]))
                checked += 1
                /// How far a text is from its place. One edge counts, because a value of the samples may be a digit narrower.
                func distance(_ text: TextAudit.Found) -> (x: Double, y: Double) {
                    (min(abs(Double(text.rect.minX) - 0.5 - left), abs(Double(text.rect.maxX) + 0.5 - right)), abs(Double(text.rect.maxY) - baseline))
                }
                // Half a point more for the soft edges of the boxes.
                if found.contains(where: { distance($0).x <= 1.5 && distance($0).y <= 1.5 }) { continue }
                if let near = found.first(where: { distance($0).x <= 10 && distance($0).y <= 8 }) {
                    moved.append("\(line), but is at \(near.rect)")
                } else {
                    unseen.append("\(line)")
                }
            }
            XCTAssertEqual(moved, [], page.name)
            // Numbers that AppKit draws are not found by the audit, and a few words have the colour of the panel.
            XCTAssertLessThanOrEqual(Double(unseen.count), Double(page.texts.split(separator: "\n").count) * 0.25, "\(page.name): \(unseen)")
        }
        XCTAssertGreaterThan(checked, 300)
    }

    private static func board(_ name: String) -> InstrumentGalleryTelemetryDriver {
        if name.hasPrefix("A-CPU") { return CutawayPanelTests.board() }
        if name.hasPrefix("A-Memory") || name.hasPrefix("A-GPU") { return MemoryGPUPanelTests.board() }
        if name.hasPrefix("A-Temperature") || name.hasPrefix("A-Fans") { return CutawayHeatPanelTests.board() }
        if name.hasPrefix("A-Battery") { return BatteryPanelTests.board(.battery) }
        if name.hasPrefix("Main") { return OverviewPanelTests.board() }
        let driver = NetworkDiskPanelTests.board()
        guard name.hasPrefix("A-Disk") else { return driver }
        driver.coordinator.activateAlert(.disk, since: Date().addingTimeInterval(-200), isNewAlert: true, condition: "Samsung T7 is 91% full", detail: "")
        return driver
    }

    // MARK: - Pointing (43)

    func testAChartListensAsSoonAsItIsShown() throws {
        let window = WindowPicture.show(CutawayShellTests.panel(Self.cpu, CutawayPanelTests.board()))
        defer { WindowPicture.close(window) }
        PictureCostTests.pause(0.2)
        let charts = DrawingGallery.views(ChartPointerView.self, in: window.contentView)
        XCTAssertFalse(charts.isEmpty)
        for chart in charts { XCTAssertFalse(chart.trackingAreas.isEmpty) }
    }
}
#endif
