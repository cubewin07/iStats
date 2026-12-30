#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// Checks on every part that is in the drawing gallery.
@MainActor
final class CutawayPartTests: XCTestCase {

    /// The parts that say where their text lies. The CPU picture is older; `CutawayPaletteTests` checks its text.
    private var describedParts: [GalleryPart] { GalleryPart.all.filter { $0.name != "cpu" } }

    // MARK: - Readings

    func testEveryPartHasTheReadingsToCompare() {
        for part in GalleryPart.all {
            let names = part.cases.map(\.name)
            XCTAssertEqual(Set(names).count, names.count, part.name)
            for name in ["board", "0", "50", "100", "missing"] { XCTAssertTrue(names.contains(name), "\(part.name) has no \(name)") }
            for item in part.cases where part.name != "cpu" {
                XCTAssertNotNil(item.ground, "\(part.name) \(item.name)")
                XCTAssertFalse(item.texts.isEmpty, "\(part.name) \(item.name)")
            }
        }
    }

    func testEveryPartDrawsEveryReadingInBothModes() async throws {
        for part in GalleryPart.all {
            for isDark in [false, true] {
                var seen: [Data] = []
                for item in part.cases {
                    let image = try await DrawingGallery.image(of: item, size: part.size, isDark: isDark, scale: 1)
                    XCTAssertEqual(CGSize(width: image.width, height: image.height), part.size)
                    let pixels = try Pixels(image).data
                    XCTAssertFalse(seen.contains(pixels), "\(part.name) \(item.name) looks like another reading, dark: \(isDark)")
                    seen.append(pixels)
                }
            }
        }
    }

    // MARK: - Text

    /// On the drawn pixels, with every reading. Like the drawings, the worst 8% under a text do not count
    /// (`reference/source/check.py`).
    func testTextIsReadableOnEveryReading() throws {
        for part in describedParts {
            for isDark in [false, true] {
                let skin = CutawayPalette.Skin(for: part.destination, dark: isDark)
                var lowest = (ratio: Double.infinity, what: "")
                for item in part.cases {
                    let ground = try Self.ground(item, of: part, isDark: isDark, scale: 2)
                    for text in item.texts {
                        let ratios = ground.colors(in: text.rect, scale: 2)
                            .map { skin[keyPath: text.color].contrastRatio(with: $0) }.sorted()
                        let ratio = try XCTUnwrap(ratios.isEmpty ? nil : ratios[Int(Double(ratios.count) * 0.08)])
                        let what = "\(text.name), \(part.name) \(item.name), \(isDark ? "dark" : "light")"
                        XCTAssertGreaterThanOrEqual(ratio, text.isLarge ? 3 : 4.5, what)
                        if !text.isLarge, ratio < lowest.ratio { lowest = (ratio, what) }
                    }
                }
                print(String(format: "CONTRAST lowest %.2f: %@", lowest.ratio, lowest.what))
            }
        }
    }

    /// Whatever the picture shows on top of its layers is text, and all of it is measured above.
    func testEveryTextIsMeasured() async throws {
        for part in describedParts {
            for isDark in [false, true] {
                for item in part.cases {
                    let picture = try Pixels(await DrawingGallery.image(of: item, size: part.size, isDark: isDark, scale: 1))
                    let ground = try Self.ground(item, of: part, isDark: isDark, scale: 1)
                    var stray: [String] = [], written = 0
                    for y in 0..<picture.height {
                        for x in 0..<picture.width where picture.differs(from: ground, x: x, y: y, by: 40) {
                            written += 1
                            let point = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
                            if !item.texts.contains(where: { $0.rect.insetBy(dx: -1, dy: -1).contains(point) }) { stray.append("\(x),\(y)") }
                        }
                    }
                    XCTAssertGreaterThan(written, 1_000, "No text was found in \(part.name) \(item.name)")
                    XCTAssertTrue(stray.isEmpty, "\(part.name) \(item.name), dark \(isDark): \(stray.count) points outside the listed texts, such as \(stray.prefix(4))")
                }
            }
        }
    }

    // MARK: - Layers

    private final class Stage: ObservableObject {
        @Published var item: GalleryCase
        init(_ item: GalleryCase) { self.item = item }
    }

    private struct StageView: View {
        @ObservedObject var stage: Stage
        let cache: PictureCache
        var body: some View { stage.item.picture(cache) }
    }

    func testANewReadingRedrawsTheLiveLayerOnly() async throws {
        for part in GalleryPart.all {
            func item(_ name: String) throws -> GalleryCase { try XCTUnwrap(part.cases.first { $0.name == name }) }
            let stage = Stage(try item("50")), cache = PictureCache()
            let window = DrawingGallery.window(StageView(stage: stage, cache: cache), size: part.size, isDark: true, scale: 1)
            defer { window.close() }
            try await DrawingGallery.waitForPicture(in: window)
            func fixed() -> [Int] { DrawingGallery.views(KeptImageView.self, in: window.contentView).map(\.changeCount) }
            func live() -> Int { DrawingGallery.views(NSView.self, in: window.contentView).compactMap { ($0 as? any CountedLiveLayer)?.changeCount }.reduce(0, +) }
            let fixedBefore = fixed(), liveBefore = live()
            XCTAssertGreaterThan(liveBefore, 0, part.name)

            stage.item = try item("100")
            try await Task.sleep(nanoseconds: 200_000_000)
            XCTAssertGreaterThan(live(), liveBefore, "\(part.name): the new reading is drawn")
            XCTAssertEqual(fixed(), fixedBefore, "\(part.name): the fixed layers stay")
            XCTAssertEqual(cache.drawCount, 1, part.name)

            // The same reading again, and nothing at all for a while.
            let after = live()
            stage.objectWillChange.send()
            try await Task.sleep(nanoseconds: 1_000_000_000)
            XCTAssertEqual(live(), after, "\(part.name): nothing moves by itself")
            XCTAssertEqual(cache.drawCount, 1, part.name)
        }
    }

    // MARK: - VoiceOver

    func testMemoryAndGPUAreReadInOrder() async throws {
        let expected: [String: [String]] = [
            "memory": ["Memory, 23.4 GB", "Pressure is normal.", "In use, out of 36 GB.", "Apps, 15.8 GB", "Wired, 3.9 GB",
                       "Compressed, 3.7 GB", "Cached files, 8.1 GB", "Free, 4.5 GB", "In total, 36 GB"],
            "gpu": ["GPU, 22 percent", "Light work, drawing 4.6 W.", "Below is the last minute.", "Tiler, sorts shapes, 8 percent",
                    "Renderer, fills pixels, 19 percent", "Display, 2 screens", "Power, 4.6 W", "Temperature, 51°", "Memory, 2.1 of 27 GB"],
        ]
        for part in describedParts {
            guard let labels = expected[part.name] else { continue }
            let item = try XCTUnwrap(part.cases.first { $0.name == "board" })
            let window = DrawingGallery.window(item.picture(PictureCache()), size: part.size, isDark: false, scale: 1)
            defer { window.close() }
            try await DrawingGallery.waitForPicture(in: window)
            // SwiftUI builds its elements only once something like VoiceOver asks for them, and then a little later.
            NSApplication.shared.finishLaunching()
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()), "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            let view = try XCTUnwrap(window.contentView)
            for _ in 0..<20 where (view.accessibilityChildren() ?? []).isEmpty {
                _ = view.accessibilityHitTest(NSPoint(x: window.frame.minX + 60, y: window.frame.maxY - 90))
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            func ask(_ element: NSObject, _ name: String) -> Any? {
                let selector = NSSelectorFromString(name)
                return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
            }
            func read(_ element: Any) -> [String] {
                guard let element = element as? NSObject else { return [] }
                let children = (ask(element, "accessibilityChildren") as? [Any] ?? []).flatMap(read)
                if !children.isEmpty { return children }
                return [ask(element, "accessibilityLabel") as? String, ask(element, "accessibilityValue") as? String].compactMap { $0 }.filter { !$0.isEmpty }
            }
            XCTAssertEqual(read(view), labels, part.name)
        }
    }

    // MARK: - Memory and GPU readings

    private func gpu(_ value: GPUSample, minute: [GPUSample] = []) -> GPUReading {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let history = (minute + [value]).enumerated().map {
            Sample(value: $0.element, timestamp: now.addingTimeInterval(Double($0.offset - minute.count)))
        }
        return GPUReading(sample: Sample(value: value, timestamp: now), history: history)
    }

    func testTheScreenFillsWithTheLoad() {
        XCTAssertEqual([0, 4.1, 19, 41, 70, 100, 250, .nan].map(GPUReading.rows), [0, 1, 5, 10, 11, 13, 13, 0])
        for renderer in stride(from: 0.0, through: 100, by: 5) {
            for tiler in stride(from: 0.0, through: 100, by: 5) {
                let column = GPUReading.column(renderer: renderer, tiler: tiler)
                XCTAssertLessThanOrEqual(column.renderer + column.tiler, 13)
                XCTAssertGreaterThanOrEqual(column.renderer, 0)
                XCTAssertEqual(column.tiler > 0, tiler > 0)
            }
        }
        XCTAssertEqual(GPUReading.column(renderer: 0, tiler: 0), .empty)
    }

    func testTheLastColumnIsTheReadingAndTimeWithoutReadingsIsEmpty() {
        let old = GPUSample(utilization: 60, rendererUtilization: 60, tilerUtilization: 10)
        let new = GPUSample(utilization: 22, rendererUtilization: 19, tilerUtilization: 8)
        let half = gpu(new, minute: Array(repeating: old, count: 30))
        XCTAssertEqual(half.columns.count, 22)
        XCTAssertEqual(half.columns.last, .init(renderer: 5, tiler: 2))
        XCTAssertEqual(half.columns.first, .empty)
        XCTAssertNotEqual(half.columns[15], .empty)
        // The first reading of all is there at once.
        XCTAssertEqual(gpu(new).columns, Array(repeating: .empty, count: 21) + [.init(renderer: 5, tiler: 2)])
    }

    func testWhatMacOSDoesNotReportStaysEmpty() {
        let noEngines = gpu(GPUSample(utilization: 50, tempCelsius: 51.4))
        XCTAssertEqual(noEngines.columns.last, .init(renderer: 10, tiler: 0), "The whole chip instead of the engines")
        XCTAssertNil(noEngines.renderer)
        XCTAssertNil(noEngines.watts)
        XCTAssertNil(noEngines.memory)
        XCTAssertEqual(noEngines.temperature, "51°")
        XCTAssertEqual(noEngines.sentence, "Busy. Below is the last minute.")
        let nothing = gpu(GPUSample(utilization: .nan))
        XCTAssertNil(nothing.percent)
        XCTAssertNil(nothing.sentence)
        XCTAssertEqual(nothing.columns, [])
    }

    func testMemoryIsWrittenLikeOnTheBoards() {
        let gigabyte: UInt64 = 1 << 30
        XCTAssertEqual(MemoryReading.text(gigabyte * 158 / 10), "15.8 GB")
        XCTAssertEqual(MemoryReading.text(gigabyte * 36, digits: 0), "36 GB")
        XCTAssertEqual(MemoryReading.text(gigabyte / 2), "512 MB")
        XCTAssertEqual(MemoryReading.text(0), "0 B")
        XCTAssertEqual(GPUReading.memory(gigabyte * 21 / 10, of: gigabyte * 27), "2.1 of 27 GB")
        XCTAssertEqual(GPUReading.memory(gigabyte / 2, of: gigabyte * 27), "512 MB of 27 GB")
        XCTAssertEqual(GPUReading.memory(gigabyte, of: nil), "1.0 GB")
    }

    // MARK: - Helpers

    private static func ground(_ item: GalleryCase, of part: GalleryPart, isDark: Bool, scale: CGFloat) throws -> Pixels {
        let draw = try XCTUnwrap(item.ground, "\(part.name) \(item.name)")
        return try Pixels(XCTUnwrap(Painter.image(size: part.size, scale: scale, isDark: isDark, isOpaque: true, draw: draw)))
    }

    /// Four bytes for each pixel: red, green, blue, unused. Row by row from the top.
    private struct Pixels {
        let width: Int, height: Int
        let data: Data

        init(_ image: CGImage) throws {
            width = image.width
            height = image.height
            let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            data = Data(bytes: try XCTUnwrap(context.data), count: width * height * 4)
        }

        func colors(in rect: CGRect, scale: CGFloat) -> [iStatsCore.RGBColor] {
            let columns = max(0, Int(rect.minX * scale))..<min(width, Int((rect.maxX * scale).rounded(.up)))
            let rows = max(0, Int(rect.minY * scale))..<min(height, Int((rect.maxY * scale).rounded(.up)))
            return rows.flatMap { y in
                columns.map { x in
                    let at = (y * width + x) * 4
                    return iStatsCore.RGBColor(red: Double(data[at]) / 255, green: Double(data[at + 1]) / 255, blue: Double(data[at + 2]) / 255)
                }
            }
        }

        func differs(from other: Pixels, x: Int, y: Int, by limit: Int) -> Bool {
            let at = (y * width + x) * 4
            return (0..<3).contains { abs(Int(data[at + $0]) - Int(other.data[at + $0])) > limit }
        }
    }
}

// MARK: - On request

extension CutawayPartTests {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    func testWritesTheGallery() async throws {
        guard let folder = environment["ISTATS_GALLERY_DIR"] else { throw XCTSkip("Set ISTATS_GALLERY_DIR to a folder") }
        let only = environment["ISTATS_GALLERY_PARTS"]?.split(separator: ",").map(String.init)
        let parts = GalleryPart.all.filter { only?.contains($0.name) ?? true }
        let names = try await DrawingGallery.write(parts, to: URL(fileURLWithPath: folder))
        print("GALLERY \(names.count) pictures in \(folder)")
        XCTAssertFalse(names.isEmpty)
    }

    /// Time of the fixed layers and of one new reading, in milliseconds. It means something only on a Mac at rest.
    func testDrawingTimes() throws {
        guard environment["ISTATS_PART_TIMES"] != nil else { throw XCTSkip("Set ISTATS_PART_TIMES=1") }
        func time(_ work: () -> Void) -> String {
            let times = (0..<40).map { _ -> Double in
                let start = DispatchTime.now().uptimeNanoseconds
                work()
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            }.sorted()
            return String(format: "median %.2f, slowest %.2f", times[20], times[39])
        }
        let memory = MemoryLive(counts: [63, 16, 15, 32, 18], selected: .apps)
        let columns = (0..<22).map { GPUReading.Column(renderer: 4 + $0 % 8, tiler: 1) }
        let panel = CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight)
        for scale in [1, 2] as [CGFloat] {
            for isDark in [false, true] {
                func draw(_ size: CGSize, opaque: Bool, _ work: (Painter) -> Void) {
                    XCTAssertNotNil(Painter.image(size: size, scale: scale, isDark: isDark, isOpaque: opaque, draw: work))
                }
                let name = "\(Int(scale))x \(isDark ? "dark" : "light")"
                print("TIMES memory fixed \(name): " + time { draw(panel, opaque: true, MemoryArt().drawBack); draw(panel, opaque: false, MemoryArt().drawFront) })
                print("TIMES memory live \(name): " + time { draw(MemoryArt.liveArea.size, opaque: false) {
                    $0.context.translateBy(x: -MemoryArt.liveArea.minX, y: -MemoryArt.liveArea.minY); MemoryLive.draw(memory, with: $0) } })
                print("TIMES gpu fixed \(name): " + time { draw(panel, opaque: true, GPUArt(screens: 2).drawBack) })
                print("TIMES gpu live \(name): " + time { draw(GPUArt.liveArea.size, opaque: false) {
                    $0.context.translateBy(x: -GPUArt.liveArea.minX, y: -GPUArt.liveArea.minY); GPULive.draw(columns, with: $0) } })
            }
        }
    }

    func testShowsTheGallery() throws {
        guard environment["ISTATS_GALLERY_WINDOW"] != nil else { throw XCTSkip("Set ISTATS_GALLERY_WINDOW=1") }
        NSApplication.shared.setActivationPolicy(.regular)
        let window = DrawingGalleryView.show()
        NSApp.activate(ignoringOtherApps: true)
        while window.isVisible {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.1), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        }
    }
}
#endif
