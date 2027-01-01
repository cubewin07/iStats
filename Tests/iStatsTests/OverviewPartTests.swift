#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// The opened Mac of Overview and the map in Settings. The checks on every part are in `CutawayPartTests`.
@MainActor
final class OverviewPartTests: XCTestCase {
    private let full = PictureStage.full(.overview)
    private let families: [MachineFamily] = [.macBookPro, .macBookAir, .macMini, .macStudio, .iMac]

    private func hasBattery(_ family: MachineFamily) -> Bool { family == .macBookPro || family == .macBookAir }

    private func content(
        _ reading: OverviewReading?, _ family: MachineFamily = .macBookPro, stage: PictureStage? = nil, fanCount: Int? = nil
    ) -> OverviewContent {
        let stage = stage ?? full
        return OverviewContent(
            reading: reading, places: OverviewPlaces(family, hasBattery: hasBattery(family), fanCount: fanCount, stage: stage), moment: stage.moment, clock: { _ in "19:30" })
    }

    private func item(_ id: String, _ content: OverviewContent) throws -> OverviewContent.Item { try XCTUnwrap(content.items.first { $0.id == id }, id) }

    // MARK: - Places

    /// From the board down to the lowest screen: nothing meets, nothing leaves the case, and no text is cut.
    func testEveryScreenHeightKeepsThePartsApart() {
        for family in families {
            for step in 0...20 {
                let scale = 0.5 + Double(step) / 40, places = OverviewPlaces(family, hasBattery: hasBattery(family), stage: full.low(scale))
                let what = "\(family) at \(scale)"
                let panes = MetricCategory.allCases.compactMap { places.pane($0)?.rect } + places.fans.map(\.frame)
                for (index, pane) in panes.enumerated() {
                    XCTAssertTrue(places.outline.contains(pane), "\(what): \(pane) in \(places.outline)")
                    for other in panes[(index + 1)...] {
                        // Two circles or a circle and a corner may share a corner of their boxes, as on the boards.
                        let shared = pane.intersection(other)
                        XCTAssertTrue(shared.isNull || min(shared.width, shared.height) <= 6, "\(what): \(pane) meets \(other)")
                    }
                }
                XCTAssertLessThanOrEqual(places.outline.maxY, places.height - 3, what)
            }
        }
    }

    func testTheTextFitsOnEveryScreenHeight() {
        for family in families {
            for step in 0...10 {
                let scale = 0.5 + Double(step) / 20
                for reading in [OverviewReading.board(family), .all(100)] where hasBattery(family) || reading == .board(family) {
                    for item in content(reading, family, stage: full.low(scale)).items {
                        for text in item.texts {
                            let what = "\(family) at \(scale), \(item.id) \(text.name) \"\(text.text)\""
                            XCTAssertTrue(item.pane.rect.insetBy(dx: -0.5, dy: -0.5).contains(text.written), "\(what): \(text.written) in \(item.pane.rect)")
                            // Names of apps and networks may end in dots.
                            if text.name != "note", text.name != "app" {
                                XCTAssertLessThanOrEqual(text.style.width(of: text.text), text.rect.width + 0.5, what)
                            }
                        }
                    }
                }
            }
        }
    }

    func testFansFollowTheMac() {
        XCTAssertEqual(OverviewPlaces(.macBookPro, hasBattery: true, stage: full).fans.count, 2)
        XCTAssertEqual(OverviewPlaces(.macBookPro, hasBattery: true, fanCount: 1, stage: full).fans.count, 1)
        XCTAssertEqual(OverviewPlaces(.macBookPro, hasBattery: true, fanCount: 0, stage: full).fans.count, 0)
        XCTAssertTrue(OverviewPlaces(.macBookAir, hasBattery: true, stage: full).fans.isEmpty)
        XCTAssertFalse(content(.board(.macBookAir), .macBookAir).items.contains { $0.category == .fan })
    }

    // MARK: - Words

    func testEachPartIsNamedAfterItsCategoryAndValue() {
        XCTAssertEqual(content(.board(.macBookPro)).items.map(\.spoken), [
            "CPU, 34 percent, mostly Xcode",
            "Memory, 23.4 GB of 36 GB used",
            "Temperature, hottest is CPU, 58 degrees Celsius",
            "Fan 1, 2,310 RPM, 21 percent of its range",
            "Fan 2, 2,490 RPM, 25 percent of its range",
            "GPU, 22 percent, 4.6 W",
            "Network, Home-5G, 12.4 MB/s down, 1.8 MB/s up",
            "Disk, 334 GB free, needs attention",
            "Battery, 78 percent, using 14.2 W, 4 h 58 m left, until about 19:30",
        ])
        XCTAssertEqual(content(.board(.iMac), .iMac).items.last?.spoken, "Power, 41.5 W, 24 to 86 W today, CPU 6.2 W, GPU 1.9 W, Screen and the rest 33.4 W")
    }

    func testVoiceOverReadsThePartsInOrder() async throws {
        for (part, family) in [(GalleryPart.overview, MachineFamily.macBookPro)] {
            let item = try XCTUnwrap(part.cases.first { $0.name == "board" })
            let spoken = try await CutawayPartTests.spoken(item, of: part)
            XCTAssertEqual(spoken.count, content(.board(family)).items.count)
            // Row by row from the top, as the eye goes.
            XCTAssertEqual(spoken.map { $0.prefix { $0 != "," } }, ["Fan 1", "Network", "Fan 2", "CPU", "GPU", "Memory", "Disk", "Temperature", "Battery"])
        }
        let mini = try XCTUnwrap(GalleryPart.settingsMap.cases.first { $0.name == "board" })
        let spoken = try await CutawayPartTests.spoken(mini, of: .settingsMap)
        XCTAssertEqual(spoken.first, "Fans settings")
        XCTAssertEqual(spoken.count, 8, "The second fan is not mentioned: \(spoken)")
        XCTAssertTrue(spoken.contains("Disk settings, 1 alert"))
    }

    func testAMissingReadingIsNeverZero() throws {
        let missing = content(.board(.macBookPro), stage: full.with(.missing("No reading.")))
        for item in missing.items {
            XCTAssertEqual(item.live.drawing, .nothing, item.id)
            XCTAssertFalse(item.live.hasLamp, item.id)
            XCTAssertFalse(item.texts.contains { $0.text.contains("0") }, item.id)
            XCTAssertTrue(item.spoken.hasSuffix("no reading"), item.spoken)
        }
        let first = content(nil, stage: full.with(.first))
        XCTAssertTrue(first.items.allSatisfy { $0.spoken.hasSuffix("waiting for the first reading") })
        XCTAssertFalse(first.items.contains { $0.texts.contains { $0.text == "—" } })
    }

    func testAPartThatIsOffLosesColourAndNumber() throws {
        let off = OverviewReading.board(.macBookPro).with { $0.gpu = .off; $0.disk = .off; $0.fans = .off }
        let shown = content(off)
        XCTAssertEqual(shown.art.off, [.gpu, .disk, .fan])
        XCTAssertEqual(try item("gpu", shown).texts.map(\.text), ["GPU"])
        XCTAssertEqual(try item("disk", shown).spoken, "Disk, turned off")
        XCTAssertFalse(try item("disk", shown).live.hasLamp, "No lamp without a reading")
        XCTAssertTrue(try item("fan0", shown).texts.isEmpty)
        XCTAssertNotEqual(shown.art.id, content(.board(.macBookPro)).art.id)
        // It stays off whatever the picture shows.
        XCTAssertEqual(try item("gpu", content(off, stage: full.with(.missing("No reading.")))).spoken, "GPU, turned off")
    }

    func testBothSpeedsShareOneUnit() throws {
        func speeds(_ down: Double, _ up: Double) throws -> [String] {
            let reading = OverviewReading.board(.macBookPro).with { $0.network = .reading(.init(kind: "Wi-Fi", name: nil, down: down, up: up, minute: [])) }
            return try item("network", content(reading)).texts.suffix(2).map(\.text)
        }
        XCTAssertEqual(try speeds(12.4e6, 1.8e6), ["↓ 12.4  ↑ 1.8", "MB/s"])
        XCTAssertEqual(try speeds(12e3, 3.4e6), ["↓ 0.0  ↑ 3.4", "MB/s"])
        XCTAssertEqual(try speeds(0, 0).first, "↓ 0  ↑ 0")
    }

    func testBarsShareTheirRoomLikeTheDrawing() {
        XCTAssertEqual(OverviewWatts.widths([1, 1, 2], least: [10, 10, 10], padding: [0, 0, 0], room: 100), [25, 25, 50])
        // What a narrow one gains, the others lose.
        XCTAssertEqual(OverviewWatts.widths([0, 1, 3], least: [20, 20, 20], padding: [0, 0, 0], room: 100), [20, 20, 60])
        XCTAssertEqual(OverviewWatts.widths([1, 1, 2], least: [10, 10, 10], padding: [20, 10, 10], room: 100), [35, 25, 40], "padding first, as the drawing does")
        XCTAssertEqual(OverviewWatts.widths([0, 0, 0], least: [20, 20, 20], padding: [0, 0, 0], room: 100), [20, 20, 20])
    }

    // MARK: - One reading

    /// A new reading of one category changes the live layer and the words of its part, and nothing else.
    func testOneReadingDrawsOnePart() throws {
        let before = content(.board(.macBookPro))
        let after = content(OverviewReading.board(.macBookPro).with { $0.cpu = .reading(.init(percent: 80, minute: [.init(x: 0, value: 10), .init(x: 1, value: 80)])) })
        XCTAssertEqual(before.art.id, after.art.id)
        XCTAssertEqual(zip(before.items, after.items).filter { $0 != $1 }.map(\.0.id), ["cpu"])
        XCTAssertEqual(zip(before.items, after.items).filter { $0.live != $1.live }.map(\.0.id), ["cpu"])
    }

    private final class Shown: ObservableObject {
        @Published var reading = OverviewReading.board(.macBookPro)
        @Published var selected: MetricCategory?
        var opened: [MetricCategory] = []
    }

    private struct Overview: View {
        @ObservedObject var shown: Shown
        let cache: PictureCache
        var body: some View {
            OverviewPicture(reading: shown.reading, family: .macBookPro, hasBattery: true, cache: cache) { category, _ in shown.opened.append(category) }
        }
    }

    private struct Map: View {
        @ObservedObject var shown: Shown
        var body: some View {
            SettingsMapPicture(family: .macBookPro, hasBattery: true, selected: shown.selected, cache: PictureCache()) { shown.selected = $0 }
        }
    }

    func testOneReadingDrawsOneLiveLayer() async throws {
        let shown = Shown(), cache = PictureCache()
        let window = DrawingGallery.window(Overview(shown: shown, cache: cache), size: full.size, isDark: true, scale: 1)
        defer { window.close() }
        try await DrawingGallery.waitForPicture(in: window)
        func counts() -> [Int] { DrawingGallery.views(NSView.self, in: window.contentView).compactMap { ($0 as? any CountedLiveLayer)?.changeCount } }
        let before = counts()
        XCTAssertEqual(before.count, 9)
        shown.reading.memory = .reading(.init(used: 30 << 30, total: 36 << 30))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(zip(before, counts()).map { $1 - $0 }.reduce(0, +), 1, "Only the memory is drawn")
        XCTAssertEqual(cache.drawCount, 1)
    }

    private func click(_ point: CGPoint, in window: NSWindow) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: point.x, y: window.frame.height - point.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await Task.sleep(nanoseconds: 100_000_000)
    }

    func testEveryPartOpensItsCategory() async throws {
        let shown = Shown()
        let window = DrawingGallery.window(Overview(shown: shown, cache: PictureCache()), size: full.size, isDark: false, scale: 1)
        defer { window.close() }
        try await DrawingGallery.waitForPicture(in: window)
        let items = content(shown.reading).items
        for item in items { try await click(CGPoint(x: item.pane.rect.midX, y: item.pane.rect.midY), in: window) }
        XCTAssertEqual(shown.opened, items.map(\.category))
    }

    func testThePartsOfTheMapCanBeChosen() async throws {
        let shown = Shown(), places = SettingsMapPlaces(.macBookPro, hasBattery: true)
        let window = DrawingGallery.window(Map(shown: shown), size: places.size, isDark: false, scale: 1)
        defer { window.close() }
        try await DrawingGallery.waitForPicture(in: window)
        for item in SettingsMapContent(places: places, watched: [], alerts: [:], selected: nil).items {
            try await click(CGPoint(x: item.pane.rect.midX, y: item.pane.rect.midY), in: window)
            XCTAssertEqual(shown.selected, item.category, item.id)
        }
    }

    // MARK: - The map

    func testTheMapKeepsItsLayersWhenAnotherPartIsChosen() {
        let places = SettingsMapPlaces(.macBookPro, hasBattery: true), all = Set(MetricCategory.allCases)
        func map(_ watched: Set<MetricCategory>, _ selected: MetricCategory?) -> SettingsMapContent {
            SettingsMapContent(places: places, watched: watched, alerts: [:], selected: selected)
        }
        XCTAssertEqual(map(all, .cpu).art.id, map(all, .disk).art.id)
        XCTAssertNotEqual(map(all, .cpu).art.id, map(all.subtracting([.gpu]), .cpu).art.id)
        XCTAssertEqual(map(all, .fan).items.filter(\.live.isSelected).map(\.id), ["fan0", "fan1"])
        XCTAssertEqual(map(all.subtracting([.gpu]), nil).items.first { $0.id == "gpu" }?.spoken, "GPU settings, not watched")
    }

    func testTheMapLeavesOutFansThatAreNotThere() {
        for (family, count) in [(MachineFamily.macBookAir, nil), (.macBookPro, 0)] as [(MachineFamily, Int?)] {
            let content = SettingsMapContent(places: .init(family, hasBattery: true, fanCount: count), watched: [], alerts: [:], selected: nil)
            XCTAssertFalse(content.items.contains { $0.category == .fan })
        }
    }

    // MARK: - Times

    /// In milliseconds. It means something only on a Mac at rest.
    func testDrawingTimes() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_PART_TIMES"] != nil else { throw XCTSkip("Set ISTATS_PART_TIMES=1") }
        func time(_ work: () -> Void) -> String {
            let times = (0..<30).map { _ -> Double in
                let start = DispatchTime.now().uptimeNanoseconds
                work()
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            }.sorted()
            return String(format: "median %.2f, slowest %.2f", times[15], times[29])
        }
        for family in families {
            let content = content(.board(family), family)
            let places = SettingsMapPlaces(family, hasBattery: hasBattery(family)), map = SettingsMapArt(places: places)
            for scale in [1, 2] as [CGFloat] {
                func image(_ size: CGSize, isOpaque: Bool, _ draw: (Painter) -> Void) { _ = Painter.image(size: size, scale: scale, isDark: true, isOpaque: isOpaque, draw: draw) }
                print("TIMES \(family) \(Int(scale))x, Overview fixed layers: \(time { image(full.size, isOpaque: true, content.art.drawBack) })")
                func live() {
                    for item in content.items {
                        image(item.pane.rect.size, isOpaque: false) {
                            $0.context.translateBy(x: -item.pane.rect.minX, y: -item.pane.rect.minY)
                            item.live.draw(with: $0)
                        }
                    }
                }
                print("TIMES \(family) \(Int(scale))x, Overview all live layers: \(time(live))")
                print("TIMES \(family) \(Int(scale))x, Settings map: \(time { image(places.size, isOpaque: false, map.drawBack) })")
            }
        }
        print("TIMES words and places: \(time { _ = content(.board(.macBookPro)) })")
    }

    /// Processor time of the whole picture when every part gets a new reading at once, the most a second can bring.
    func testCostOfAReading() async throws {
        guard ProcessInfo.processInfo.environment["ISTATS_PART_TIMES"] != nil else { throw XCTSkip("Set ISTATS_PART_TIMES=1") }
        func used() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) * 1e3 + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e3
        }
        let shown = Shown(), cache = PictureCache()
        let window = DrawingGallery.window(Overview(shown: shown, cache: cache), size: full.size, isDark: true, scale: 2)
        defer { window.close() }
        try await DrawingGallery.waitForPicture(in: window)
        func run(_ change: (Int) -> Void) async throws -> Double {
            let before = used()
            for step in 0..<40 {
                change(step)
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            return (used() - before) / 40
        }
        _ = try await run { shown.reading = $0 % 2 == 0 ? .all(50) : .all(60) }
        let idle = try await run { _ in }, all = try await run { shown.reading = .all(Double(40 + $0)) }
        let one = try await run { step in shown.reading.memory = .reading(.init(used: UInt64(step + 1) << 29, total: 36 << 30)) }
        print(String(format: "TIMES a new reading in the window: all parts %.1f ms, one part %.1f ms, none %.1f ms", all - idle, one - idle, idle))
        XCTAssertEqual(cache.drawCount, 1)
        XCTAssertLessThan(all - idle, 30, "3% of a second")
    }
}
#endif
