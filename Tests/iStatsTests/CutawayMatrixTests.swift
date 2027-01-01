#if DEBUG
import AppKit
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

/// Finds every text of a window and whether all of it can be seen. SwiftUI hands each text to a renderer, which paints a box in
/// a colour of its own in place of the letters. What is missing of a box afterwards is cut off or lies below something else.
@available(macOS 15, *)
@MainActor
final class TextAudit {
    struct Found: CustomStringConvertible {
        /// From the upper left corner of the window.
        let rect: CGRect
        let share: Double
        let isTruncated: Bool
        let size: CGFloat
        var description: String {
            String(format: "%.0f %.0f %.0f×%.0f, %.0f%% seen%@", rect.minX, rect.minY, rect.width, rect.height, share * 100, isTruncated ? ", shortened" : "")
        }
    }

    final class Log: @unchecked Sendable {
        struct Entry { let size: CGSize, isTruncated: Bool, height: CGFloat }
        private let lock = NSLock()
        private var entries = [Entry]()
        func reset() { lock.withLock { entries = [] } }
        var all: [Entry] { lock.withLock { entries } }
        func add(_ entry: Entry) -> Int { lock.withLock { entries.append(entry); return entries.count - 1 } }
    }

    struct Marker: TextRenderer {
        var generation: Int
        let log: Log
        /// Animatable, so that a new number draws every text again.
        var animatableData: Double { get { Double(generation) } set { generation = Int(newValue) } }

        func draw(layout: Text.Layout, in context: inout GraphicsContext) {
            guard generation > 0 else {
                for line in layout { context.draw(line) }
                return
            }
            for line in layout {
                // Around the letters: from the height of a capital to the baseline.
                let bounds = line.typographicBounds, height = bounds.ascent * 0.72
                let rect = CGRect(x: bounds.origin.x + 0.5, y: bounds.origin.y - height, width: bounds.width - 1, height: height)
                guard rect.width > 0 else { continue }
                let id = log.add(.init(size: rect.size, isTruncated: layout.isTruncated, height: bounds.ascent + bounds.descent))
                context.fill(Path(rect), with: .color(TextAudit.color(id)))
            }
        }
    }

    private struct Host: View {
        @ObservedObject var state: State
        let content: AnyView
        final class State: ObservableObject { @Published var generation = 0 }
        let log: Log
        var body: some View { content.textRenderer(Marker(generation: state.generation, log: log)) }
    }

    nonisolated private static let steps = 7, step = 40
    private static let mostTexts = 340
    nonisolated static func color(_ id: Int) -> Color {
        let id = id % (steps * steps * steps - 1) + 1
        return Color(.sRGB, red: Double(id % steps * step) / 255, green: Double(id / steps % steps * step) / 255, blue: Double(id / steps / steps * step) / 255)
    }

    let window: NSWindow
    private let log = Log(), state = Host.State()
    private static let scale = 2

    init(_ view: some View, size: CGSize, isDark: Bool) {
        window = DrawingGallery.window(Host(state: state, content: AnyView(view), log: log), size: size, isDark: isDark, scale: CGFloat(Self.scale))
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    func bitmap() throws -> NSBitmapImageRep {
        let content = try XCTUnwrap(window.contentView)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(content.bounds.width) * Self.scale, pixelsHigh: Int(content.bounds.height) * Self.scale, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB))
        bitmap.size = content.bounds.size
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return bitmap
    }

    /// Every text that can be seen at least in part.
    func texts() throws -> [Found] {
        let plain = try bitmap()
        var marked = plain, entries = [Log.Entry]()
        // A panel has about 100 texts. A slow computer may draw them several times for one picture, and then the colours
        // run out: take the picture again.
        for attempt in 0..<5 where attempt == 0 || entries.count >= Self.mostTexts {
            if attempt > 0 { PictureCostTests.pause(0.3) }
            log.reset()
            state.generation += 1
            PictureCostTests.pause(0.03)
            marked = try bitmap()
            entries = log.all
        }
        state.generation = 0
        XCTAssertLessThan(entries.count, Self.mostTexts, "Too many texts for the colours")
        let a = try XCTUnwrap(plain.bitmapData), b = try XCTUnwrap(marked.bitmapData), row = marked.bytesPerRow
        var count = [Int](repeating: 0, count: entries.count), box = [(x0: Int, y0: Int, x1: Int, y1: Int)](repeating: (.max, .max, 0, 0), count: entries.count)
        for y in 0..<marked.pixelsHigh {
            for x in 0..<marked.pixelsWide {
                let at = y * row + x * 4
                guard a[at] != b[at] || a[at + 1] != b[at + 1] || a[at + 2] != b[at + 2] else { continue }
                var id = 0, isExact = true
                for channel in [2, 1, 0] {
                    let value = Int(b[at + channel]), level = (value + Self.step / 2) / Self.step
                    if abs(value - level * Self.step) > 3 { isExact = false }
                    id = id * Self.steps + level
                }
                id -= 1
                guard isExact, entries.indices.contains(id) else { continue }
                count[id] += 1
                box[id] = (min(box[id].x0, x), min(box[id].y0, y), max(box[id].x1, x), max(box[id].y1, y))
            }
        }
        let scale = CGFloat(Self.scale)
        // A row or column of pixels alone is a colour of the panel itself, or the soft edge of another box.
        return entries.indices.filter { count[$0] > 12 && box[$0].y1 - box[$0].y0 > 1 && box[$0].x1 - box[$0].x0 > 1 }.map { id in
            let entry = entries[id], box = box[id]
            // Without the soft pixels at the edges.
            let whole = max(1, (entry.size.width * scale - 2) * (entry.size.height * scale - 2))
            return Found(
                rect: CGRect(x: CGFloat(box.x0) / scale, y: CGFloat(box.y0) / scale, width: CGFloat(box.x1 - box.x0 + 1) / scale, height: CGFloat(box.y1 - box.y0 + 1) / scale),
                share: min(1, Double(count[id]) / whole), isTruncated: entry.isTruncated, size: entry.height)
        }
    }
}

/// Every panel, tab and Settings page of every Mac of `CutawayMacs.swift` (design.md §10), light and dark, at full and smallest
/// height. One test for each panel, so that several processes can share them:
/// `xcodebuild test-without-building … -only-testing:iStatsTests/CutawayMatrixTests/testCPU`.
///
/// They find by themselves: an empty picture, text that is cut off or lies below something else, and a 0 where a reading is
/// missing. `ISTATS_MATRIX_DIR=<folder>` also writes every picture; `ISTATS_MATRIX_MACS=Pro,Air` takes only these Macs.
@MainActor
final class CutawayMatrixTests: XCTestCase {
    private static let environment = ProcessInfo.processInfo.environment

    static var writesPictures: Bool { environment["ISTATS_MATRIX_DIR"] != nil }
    private static func isWanted(_ mac: String) -> Bool { environment["ISTATS_MATRIX_MACS"]?.split(separator: ",").contains { $0 == mac } ?? true }

    /// A low screen, as in the tests of the panels.
    static let lowHeight: CGFloat = 560

    // MARK: - Panels

    func testOverview() throws { try check(.overview) }
    func testCPU() throws { try check(.category(.cpu)) }
    func testMemory() throws { try check(.category(.memory)) }
    func testGPU() throws { try check(.category(.gpu)) }
    func testTemperature() throws { try check(.category(.thermal)) }
    func testFans() throws { try check(.category(.fan)) }
    func testNetwork() throws { try check(.category(.network)) }
    func testDisk() throws { try check(.category(.disk)) }
    func testPower() throws { try check(.category(.power)) }

    func testChargers() throws {
        for charger in CutawayMac.Charger.allCases {
            let driver = CutawayMac.driver(with: charger)
            for tab in [PopoverTab.overview, .charger] {
                try check(.category(.power), driver, tab, name: "\(charger)", isEmpty: false)
            }
        }
    }

    private func check(_ destination: PanelDestination) throws {
        for mac in CutawayMac.all where Self.isWanted(mac.id) {
            let tabs = destination == .overview ? [PopoverTab.overview]
                : CutawayTabs.tabs(for: destination, hasBattery: mac.hasBattery, hasFans: !mac.fans.isEmpty)
            // The other moments look the same on every Mac with the same parts.
            let moments: [CutawayMac.Moment] = ["Pro", "Mini", "Air"].contains(mac.id) ? CutawayMac.Moment.allCases : [.live]
            for moment in moments {
                let driver = mac.driver(for: destination, moment)
                for tab in tabs.isEmpty ? [.overview] : tabs {
                    try check(destination, driver, tab, name: "\(mac.id)-\(moment)", isEmpty: moment == .first || moment == .nothing)
                }
            }
        }
    }

    private func check(_ destination: PanelDestination, _ driver: CutawayMac.Driver, _ tab: PopoverTab, name: String, isEmpty: Bool) throws {
        guard #available(macOS 15, *) else { throw XCTSkip("Needs macOS 15 to look at the texts") }
        // The lowest a panel gets, where only the number and the cards are left. It looks the same on every tab.
        let lowest = tab == .overview ? [StageLayout.minimumHeight] : []
        for height in [Cutaway.Size.panelHeight, Self.lowHeight] + lowest {
            for isDark in height < Self.lowHeight ? [false] : [false, true] {
                let name = "\(destination.storageKey)-\(tab)-\(name)-\(Int(height))\(isDark ? "-Dark" : "")"
                let audit = TextAudit(CutawayShellTests.panel(destination, driver, tab: tab), size: CGSize(width: 420, height: height), isDark: isDark)
                defer { audit.close() }
                try Self.settle(audit.window)
                var bitmap = try audit.bitmap()
                // While the picture is drawn there is one plain colour between the title and the tabs.
                for _ in 0..<100 where Self.colors(bitmap, from: 50, to: 120) < Self.leastColors {
                    PictureCostTests.pause(0.1)
                    bitmap = try audit.bitmap()
                }
                try Self.write(bitmap, name)
                XCTAssertGreaterThanOrEqual(Self.colors(bitmap, from: 50, to: 120), Self.leastColors, "The picture of \(name) is empty")
                XCTAssertGreaterThan(Self.colors(bitmap), 150, "\(name) is empty")
                // Where the text is does not depend on the mode.
                guard !isDark else { continue }
                for problem in try Self.problems(audit) { XCTFail("\(name): \(problem)") }
                if isEmpty, height == Cutaway.Size.panelHeight {
                    for text in try Self.words(audit.window) where Self.hasZero(text) { XCTFail("\(name): a made-up 0 in “\(text)”") }
                }
            }
        }
    }

    // MARK: - Settings

    func testSettingsPages() throws { try checkSettings([.general, .menuBar, .notifications, .about]) }
    func testSettingsProcessorPages() throws { try checkSettings([.cpu, .memory, .gpu].map { .category($0) }) }
    func testSettingsHeatPages() throws { try checkSettings([.thermal, .fan, .power].map { .category($0) }) }
    func testSettingsOtherPages() throws { try checkSettings([.network, .disk].map { .category($0) }) }

    func testSettingsPagesAreAllThere() { XCTAssertEqual(Set(MetricCategory.allCases), [.cpu, .memory, .gpu, .thermal, .fan, .power, .network, .disk]) }

    private func checkSettings(_ sections: [SettingsSection]) throws {
        guard #available(macOS 15, *) else { throw XCTSkip("Needs macOS 15 to look at the texts") }
        for mac in CutawayMac.all where Self.isWanted(mac.id) {
            for moment in mac.id == "Pro" ? CutawayMac.Moment.allCases : [.live] {
                let driver = mac.driver(for: .overview, moment), standIn = CutawayAlertsPageTests.StandIn()
                for section in sections {
                    for size in [Cutaway.SettingsSize.window, Cutaway.SettingsSize.smallestWindow] {
                        for isDark in [false, true] {
                            let name = "settings-\(section.storageKey)-\(mac.id)-\(moment)-\(Int(size.height))\(isDark ? "-Dark" : "")"
                            let audit = TextAudit(Self.settings(section, driver, standIn), size: size, isDark: isDark)
                            defer { audit.close() }
                            try Self.settle(audit.window)
                            let bitmap = try audit.bitmap()
                            try Self.write(bitmap, name)
                            XCTAssertGreaterThan(Self.colors(bitmap), 150, "\(name) is empty")
                            guard !isDark else { continue }
                            for problem in try Self.problems(audit) { XCTFail("\(name): \(problem)") }
                        }
                    }
                }
            }
        }
    }

    static func settings(_ section: SettingsSection, _ driver: CutawayMac.Driver, _ standIn: CutawayAlertsPageTests.StandIn) -> some View {
        let navigation = SettingsNavigationModel(store: driver.preferences)
        navigation.select(section)
        return CutawaySettings(
            store: driver.preferences, coordinator: driver.coordinator, navigation: navigation, actions: CutawaySettingsTests.Asked().actions,
            banners: standIn.banners,
            updates: UpdateManager(
                preferencesStore: driver.preferences, currentVersionProvider: { CutawaySettingsTests.version }, feedFetcher: CutawaySettingsTests.NoFeed()),
            version: CutawaySettingsTests.version)
    }

    // MARK: - The checks themselves

    /// They would be worth nothing if they found nothing.
    func testTheChecksFindWhatIsWrong() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("Needs macOS 15 to look at the texts") }
        func problems(_ view: some View) throws -> [String] {
            let audit = TextAudit(ZStack { Color.white; view }, size: CGSize(width: 200, height: 100), isDark: false)
            defer { audit.close() }
            PictureCostTests.pause(0.1)
            return try Self.problems(audit)
        }
        XCTAssertEqual(try problems(Text("Whole")), [])
        XCTAssertTrue(try problems(Text("Much too long for its room").lineLimit(1).frame(width: 60)).first?.contains("shortened") == true)
        XCTAssertTrue(try problems(Text("Cut off").fixedSize().frame(width: 20).clipped()).first?.contains("seen") == true)
        XCTAssertTrue(try problems(ZStack { Text("Two words"); Text("on top").offset(x: 6) }).first?.contains("seen") == true)
        for text in ["0%", "CPU, 0 percent", "0 of 36 GB", "0°", "0 RPM", "0.0 W", "0"] { XCTAssertTrue(Self.hasZero(text), text) }
        for text in ["100%", "10:07", "30 seconds", "—", "0–100% scale", "20 GB", "2.0 GHz"] { XCTAssertFalse(Self.hasZero(text), text) }
    }

    /// A 0 that stands for a reading.
    static func hasZero(_ text: String) -> Bool {
        text.range(of: #"(?<![\d.,:–-])0([.,]0+)?(?![\d.,:–])\s?(%|°|[KMG]?B\b|W\b|RPM|GHz|ms|percent|degrees|watts|of \d|$)"#, options: .regularExpression) != nil
    }

    static func words(_ window: NSWindow) throws -> [String] {
        try SettingsWindowProbe.elements(in: window, atLeast: 8).flatMap { [$0.name, $0.value] }
            + DrawingGallery.views(ChartNumbersView.self, in: window.contentView).map(\.text)
    }

    /// Goes through everything that scrolls. A text at the edge of what scrolls is whole at another place.
    @available(macOS 15, *)
    static func problems(_ audit: TextAudit) throws -> [String] {
        let content = try XCTUnwrap(audit.window.contentView)
        let scroll = DrawingGallery.views(NSScrollView.self, in: content).max { $0.frame.height * $0.frame.width < $1.frame.height * $1.frame.width }
        func look() throws -> [String] {
            let edges = scroll.map { scroll -> [CGFloat] in
                let frame = scroll.convert(scroll.bounds, to: nil)
                return [content.bounds.height - frame.maxY, content.bounds.height - frame.minY]
            } ?? []
            return try audit.texts().compactMap { text in
                let isAtEdge = edges.contains { abs(text.rect.minY - $0) < 2 || abs(text.rect.maxY - $0) < 2 || (text.rect.minY < $0 && text.rect.maxY > $0) }
                return text.isTruncated || (text.share < 0.96 && !isAtEdge) ? "\(text)" : nil
            }
        }
        var found = try look()
        if let scroll, let document = scroll.documentView {
            let page = scroll.contentView.bounds.height, end = document.frame.height - page
            var y = CGFloat(0)
            while y < end - 1 {
                y = min(end, y + max(40, page - 40))
                scroll.contentView.scroll(to: CGPoint(x: 0, y: document.isFlipped ? y : end - y))
                scroll.reflectScrolledClipView(scroll.contentView)
                PictureCostTests.pause(0.05)
                found += try look().map { $0 + ", scrolled to \(Int(y))" }
            }
        }
        // Numbers of AppKit shrink instead. They must stay readable.
        for numbers in DrawingGallery.views(ChartNumbersView.self, in: content) where numbers.shrink < 0.85 {
            found.append("“\(numbers.text)” shrinks to \(numbers.shrink)")
        }
        return found
    }

    /// Until the drawn pictures are there.
    static func settle(_ window: NSWindow) throws {
        PictureCostTests.pause(0.12)
        let end = Date().addingTimeInterval(20)
        while PictureCache.shared.isDrawing || DrawingGallery.views(HeatImageView.self, in: window.contentView).contains(where: \.isWaiting)
            || DrawingGallery.views(KeptImageView.self, in: window.contentView).isEmpty {
            guard Date() < end else { throw DrawingGallery.Problem(errorDescription: "The picture was not drawn within 20 seconds") }
            PictureCostTests.pause(0.02)
        }
        PictureCostTests.pause(0.05)
    }

    private static let leastColors = 30

    /// - Parameters: Points from the top.
    static func colors(_ bitmap: NSBitmapImageRep, from top: Int = 0, to bottom: Int = .max) -> Int {
        guard let data = bitmap.bitmapData else { return 0 }
        var colors = Set<UInt32>()
        for y in stride(from: top * 2, to: min(bitmap.pixelsHigh, bottom == .max ? .max : bottom * 2), by: 9) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 7) {
                let pixel = data + y * bitmap.bytesPerRow + x * 4
                colors.insert(UInt32(pixel[0]) << 16 | UInt32(pixel[1]) << 8 | UInt32(pixel[2]))
            }
        }
        return colors.count
    }

    static func write(_ bitmap: NSBitmapImageRep, _ name: String) throws {
        guard let folder = environment["ISTATS_MATRIX_DIR"] else { return }
        let url = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url.appendingPathComponent("\(name).png"))
    }
}
#endif
