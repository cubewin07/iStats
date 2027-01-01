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
            for item in part.cases {
                XCTAssertNotNil(item.ground, "\(part.name) \(item.name)")
                XCTAssertNotNil(item.fixed, "\(part.name) \(item.name)")
                XCTAssertFalse(item.places.isEmpty, "\(part.name) \(item.name)")
                if part.name != "cpu" { XCTAssertFalse(item.texts.isEmpty, "\(part.name) \(item.name)") }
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

    /// For example, a clip to an empty shape does not limit a gradient: a part at 0% once filled its whole pane.
    func testAReadingStaysInItsPlaces() throws {
        for part in GalleryPart.all {
            for isDark in [false, true] {
                for item in part.cases {
                    let ground = try Self.ground(item, of: part, isDark: isDark, scale: 1)
                    let fixed = try Self.pixels(try XCTUnwrap(item.fixed), size: part.size, isDark: isDark, scale: 1)
                    let stray = ground.differences(from: fixed, by: 1).filter { point in
                        !item.places.contains { $0.insetBy(dx: -1, dy: -1).contains(point) }
                    }
                    XCTAssertTrue(stray.isEmpty, "\(part.name) \(item.name), dark \(isDark): \(stray.count) points outside its places, such as \(stray.prefix(3))")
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
                            .map { (text.ownColor?(isDark) ?? skin[keyPath: text.color]).contrastRatio(with: $0) }.sorted()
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
                    let written = picture.differences(from: ground, by: 40)
                    XCTAssertGreaterThan(written.count, 1_000, "No text was found in \(part.name) \(item.name)")
                    let stray = written.filter { point in !item.texts.contains { $0.rect.insetBy(dx: -1, dy: -1).contains(point) } }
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

    // MARK: - Helpers

    /// What VoiceOver reads, in its order. SwiftUI may start at the bottom of a picture: `accessibilitySortPriority` helps.
    /// - Parameter pressing: The start of the label of a button to press first, as VoiceOver does.
    static func spoken(_ item: GalleryCase, of part: GalleryPart, pressing: String? = nil) async throws -> [String] {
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
        func find(_ label: String, in element: Any) -> NSObject? {
            guard let element = element as? NSObject else { return nil }
            if (ask(element, "accessibilityLabel") as? String)?.hasPrefix(label) == true { return element }
            return (ask(element, "accessibilityChildren") as? [Any] ?? []).lazy.compactMap { find(label, in: $0) }.first
        }
        if let pressing {
            let button = try XCTUnwrap(find(pressing, in: view), "\(pressing) is missing")
            // The elements of SwiftUI answer this without saying that they follow the protocol.
            let press = NSSelectorFromString("accessibilityPerformPress")
            XCTAssertTrue(button.responds(to: press), "\(pressing) is no button")
            typealias Press = @convention(c) (NSObject, Selector) -> Bool
            XCTAssertTrue(unsafeBitCast(button.method(for: press), to: Press.self)(button, press), "\(pressing) is no button")
            try await Task.sleep(nanoseconds: 600_000_000)
        }
        return read(view)
    }

    private static func ground(_ item: GalleryCase, of part: GalleryPart, isDark: Bool, scale: CGFloat) throws -> Pixels {
        try pixels(XCTUnwrap(item.ground, "\(part.name) \(item.name)"), size: part.size, isDark: isDark, scale: scale)
    }

    private static func pixels(_ draw: (Painter) -> Void, size: CGSize, isDark: Bool, scale: CGFloat) throws -> Pixels {
        try Pixels(XCTUnwrap(Painter.image(size: size, scale: scale, isDark: isDark, isOpaque: true, draw: draw)))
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

        /// Centres of the points that differ, for pictures at 1x.
        func differences(from other: Pixels, by limit: Int) -> [CGPoint] {
            let a = [UInt8](data), b = [UInt8](other.data)
            return (0..<(width * height)).compactMap { index in
                let differs = (0..<3).contains { abs(Int(a[index * 4 + $0]) - Int(b[index * 4 + $0])) > limit }
                return differs ? CGPoint(x: Double(index % width) + 0.5, y: Double(index / width) + 0.5) : nil
            }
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
