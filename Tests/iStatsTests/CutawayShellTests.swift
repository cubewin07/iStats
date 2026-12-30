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
        for destination in PanelDestination.strip(categories: MetricCategory.allCases) {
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

    // MARK: - Helpers

    static func folder() throws -> URL {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_SHELL_DIR"] else { throw XCTSkip("Set ISTATS_SHELL_DIR") }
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
    static func bitmap<V: View>(_ view: V, size: CGSize, isDark: Bool, scale: CGFloat = 2, settle: Double = 0.4) throws -> NSBitmapImageRep {
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -10_000, y: -10_000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view.environment(\.displayScale, scale).environment(\.colorScheme, isDark ? .dark : .light))
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(settle)
        let content = try XCTUnwrap(window.contentView)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB))
        bitmap.size = size
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return bitmap
    }

    static func write<V: View>(_ view: V, size: CGSize, isDark: Bool, scale: CGFloat = 2, to url: URL) throws {
        let bitmap = try bitmap(view, size: size, isDark: isDark, scale: scale)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}
