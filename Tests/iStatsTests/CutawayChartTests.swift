#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

@MainActor
final class CutawayChartTests: XCTestCase {

    // MARK: - Every chart

    func testEveryChartDrawsNoneOneAndAllReadingsInBothModes() async throws {
        for item in ChartGalleryCase.all {
            for isDark in [false, true] {
                var seen: [Data] = []
                for readings in ChartGalleryCase.Readings.allCases {
                    let pixels = try await Self.pixels(item.view(readings), size: item.size, isDark: isDark)
                    XCTAssertFalse(seen.contains(pixels), "\(item.name) with \(readings) looks like fewer readings, dark: \(isDark)")
                    seen.append(pixels)
                }
            }
        }
    }

    /// The pointer moves over a chart many times a second. Its image must stay.
    func testPointingDrawsNoChartAgain() async throws {
        for item in ChartGalleryCase.all where item.canScrub {
            let scrub = ChartScrub()
            let window = DrawingGallery.window(item.view(scrub: scrub), size: item.size, isDark: true, scale: 1)
            defer { window.contentView = nil; window.close() }
            try await Task.sleep(nanoseconds: 150_000_000)
            let images = DrawingGallery.views(PictureLiveView.self, in: window.contentView)
            XCTAssertFalse(images.isEmpty, item.name)
            let before = images.map(\.changeCount), empty = try DrawingGallery.image(of: window, scale: 1)
            let pointer = try XCTUnwrap(DrawingGallery.views(ChartPointerView.self, in: window.contentView).first, item.name)
            for step in 1...10 {
                pointer.point(atX: pointer.bounds.width * CGFloat(step) / 12)
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            XCTAssertNotNil(scrub.model.moment, item.name)
            XCTAssertNotEqual(try Self.data(DrawingGallery.image(of: window, scale: 1)), try Self.data(empty), "\(item.name): the pointer shows")
            XCTAssertEqual(images.map(\.changeCount), before, item.name)
            pointer.leave()
            try await Task.sleep(nanoseconds: 50_000_000)
            XCTAssertTrue(scrub.model.isNow, item.name)
        }
    }

    // MARK: - Pointing

    func testTheArrowKeysGoFromReadingToReading() throws {
        let points = (0..<5).map { ChartPoint(timestamp: Double($0), value: Double($0) * 10) }
        let scrub = ChartScrub(), view = ChartPointerView()
        view.target = .init(
            chart: "a", plot: ChartPlot(start: 0, end: 4, maximum: 40, rect: CGRect(x: 0, y: 0, width: 100, height: 10)), points: points,
            longestGap: 3, scrub: scrub)
        XCTAssertTrue(view.acceptsFirstResponder)
        func press(_ code: UInt16) throws {
            view.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code)))
        }
        func value() -> Double? { scrub.model.reading(in: points, longestGap: 3)?.value }
        try press(PanelKeyMap.leftArrowKeyCode)
        XCTAssertEqual(value(), 30)
        try press(PanelKeyMap.leftArrowKeyCode)
        XCTAssertEqual(value(), 20)
        for _ in 0..<2 { try press(PanelKeyMap.rightArrowKeyCode) }
        XCTAssertEqual(value(), 40)
        try press(PanelKeyMap.rightArrowKeyCode)
        XCTAssertTrue(scrub.model.isNow)
        view.point(atX: 26)
        XCTAssertEqual(value(), 10, "The stored reading, not a value between two")
    }

    func testTheScaleGoesBothWays() {
        let plot = ChartPlot(start: 100, end: 160, maximum: 50, rect: CGRect(x: 0, y: 1, width: 120, height: 40))
        XCTAssertEqual(plot.x(130), 60)
        XCTAssertEqual(plot.time(atX: 60), 130)
        XCTAssertEqual(plot.y(0), 41)
        XCTAssertEqual(plot.y(50), 1)
        XCTAssertEqual(plot.y(80), 1, "Beyond the scale is its edge")
        var down = plot
        down.isUpsideDown = true
        XCTAssertEqual(down.y(50), 41)
        XCTAssertEqual(ChartPlot(start: 5, end: 5, maximum: 0, rect: plot.rect).x(5), 120, "One moment is now")
    }

    // MARK: - MinuteArea

    func testAGapInTheMinuteStaysEmpty() throws {
        let points = (0...60).filter { $0 < 20 || $0 > 40 }.map { ChartPoint(timestamp: Double($0), value: 10) }
        let area = MinuteArea(destination: .category(.cpu), size: CGSize(width: 120, height: 22), points: points, longestGap: 3, style: .line, maximum: 20)
        let image = try XCTUnwrap(Painter.image(size: area.size, scale: 1, isDark: true, isOpaque: false) { MinuteArea.draw(area.shown, $0) })
        let alpha = try Self.data(image)
        func isDrawn(_ x: Int) -> Bool { (0..<22).contains { alpha[($0 * 120 + x) * 4 + 3] > 0 } }
        XCTAssertTrue(isDrawn(10))
        XCTAssertFalse(isDrawn(60))
        XCTAssertTrue(isDrawn(110))
    }

    /// A pause takes the colour out of the chart, by the measure of the boards.
    func testAPausedChartIsPale() {
        let color = iStatsCore.RGBColor(red: 1, green: 0, blue: 0).saturated(by: 0.3)
        XCTAssertEqual(color.red, 0.213 + 0.787 * 0.3, accuracy: 1e-9)
        XCTAssertEqual(color.green, 0.213 * 0.7, accuracy: 1e-9)
        XCTAssertNotEqual(
            ChartInk.accent.color(for: .category(.cpu), dark: true, isPaused: true), ChartInk.accent.color(for: .category(.cpu), dark: true))
    }

    func testTheWordsForVoiceOver() {
        XCTAssertEqual(ChartText.ago(35), "35 s ago")
        XCTAssertEqual(ChartText.ago(59.7), "1 min ago")
        XCTAssertEqual(ChartText.ago(3600), "1 h ago")
        XCTAssertEqual(ChartText.ago(5400), "1 h 30 m ago")
        XCTAssertEqual(
            ChartText.summary("CPU", "minute", [12, 40, 20]) { "\(Int($0))%" }, "CPU over the last minute, from 12% to 40%")
        XCTAssertEqual(ChartText.summary("CPU", "minute", []) { "\($0)" }, "CPU over the last minute, nothing recorded")
    }

    // MARK: - Stack, lanes and bars

    /// The numbers under a stack are the stored readings, also after a pause.
    func testTheStackReadsTheStoredMoment() {
        let moments = [0.0, 2, 4, 20].map { StackedCurve.Moment(timestamp: $0, values: [$0, 1]) }
        var model = ScrubModel()
        XCTAssertEqual(StackedMinute.reading(at: model, in: moments, longestGap: 6)?.timestamp, 20)
        model.point(at: 2.9, on: "", points: moments.map { ChartPoint(timestamp: $0.timestamp, value: $0.total) }, longestGap: 6)
        XCTAssertEqual(StackedMinute.reading(at: model, in: moments, longestGap: 6)?.values, [2, 1])
        model.point(at: 12, on: "", points: moments.map { ChartPoint(timestamp: $0.timestamp, value: $0.total) }, longestGap: 6)
        XCTAssertNil(StackedMinute.reading(at: model, in: moments, longestGap: 6))
    }

    func testTightMemoryBecomesStretches() {
        func levels(_ values: [Double]) -> [ChartPoint] { values.enumerated().map { ChartPoint(timestamp: Double($0.offset) * 60, value: $0.element) } }
        XCTAssertEqual(PressureLine.stretches(of: levels([0, 1, 2, 0, 0.2, 1]), longestGap: 180), [60...120, 300...300])
        XCTAssertEqual(PressureLine.stretches(of: levels([0, 0]), longestGap: 180), [])
        XCTAssertEqual(PressureLine.stretches(of: [levels([1])[0], ChartPoint(timestamp: 900, value: 1)], longestGap: 180), [0...0, 900...900])
    }

    func testTheColoursOfPressureStayInOrder() {
        let plot = ChartPlot(start: 0, end: 1000, maximum: 1, rect: CGRect(x: 0, y: 0, width: 100, height: 10))
        let red = iStatsCore.RGBColor(red: 1, green: 0, blue: 0), blue = iStatsCore.RGBColor(red: 0, green: 0, blue: 1)
        for tight in [[0.0...10], [-50...5, 20...30, 40...500], [990...1000], [-100...1100]] {
            let stops = PressureLine.stops(tight, plot, blue, red)
            XCTAssertEqual(stops.map(\.position), stops.map(\.position).sorted())
            XCTAssertEqual(stops.first?.position, 0)
            XCTAssertEqual(stops.last?.position, 1)
        }
        XCTAssertEqual(PressureLine.stops([-100...1100], plot, blue, red).map(\.color), [red, red])
    }

    func testLanesJoinMinutesOfEqualUse() {
        XCTAssertEqual(
            Lanes.spans([nil, 0, 100, 90, 50, 10, 1], busiest: 100),
            [.init(minutes: 2...3, strength: 1), .init(minutes: 4...4, strength: 0.6), .init(minutes: 5...5, strength: 0.3)])
        XCTAssertEqual(Lanes.spans([0, nil], busiest: 0), [])
    }

    func testBarsFillTheirWidth() {
        XCTAssertEqual(ScaleBar.widths([1, 3], in: 82), [20, 60])
        let widths = ScaleBar.widths([1000, 0.001], in: 102)
        XCTAssertEqual(widths, [97, 3], "A small part stays visible")
        XCTAssertEqual(PairedBars.width(52, of: 52), 196)
        XCTAssertEqual(PairedBars.width(0, of: 52), 5)
    }

    // MARK: - On request

    func testWritesTheChartGallery() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["ISTATS_CHART_DIR"] else { throw XCTSkip("Set ISTATS_CHART_DIR to a folder") }
        let folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for item in ChartGalleryCase.all {
            for isDark in [false, true] {
                let mine = try await Self.image(item.view(), size: item.size, isDark: isDark, scale: 2)
                let board = item.board.flatMap { board in
                    environment["ISTATS_CHART_BOARDS"].flatMap { NSImage(contentsOfFile: "\($0)/\(board.name)\(isDark ? "-Dark" : "").png") }?
                        .cgImage(forProposedRect: nil, context: nil, hints: nil)?
                        .cropping(to: CGRect(x: board.origin.x * 2, y: board.origin.y * 2, width: item.size.width * 2, height: item.size.height * 2))
                }
                // The board above, ours below.
                let images = [board, mine].compactMap { $0 }
                let context = try XCTUnwrap(CGContext(
                    data: nil, width: mine.width, height: (mine.height + 8) * images.count, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
                for (index, image) in images.reversed().enumerated() {
                    context.draw(image, in: CGRect(x: 0, y: index * (mine.height + 8), width: image.width, height: image.height))
                }
                let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    .write(to: folder.appendingPathComponent("\(item.name)\(isDark ? "-Dark" : "").png"))
            }
        }
    }

    // MARK: - Helpers

    static func image(_ view: some View, size: CGSize, isDark: Bool, scale: CGFloat) async throws -> CGImage {
        let window = DrawingGallery.window(view, size: size, isDark: isDark, scale: scale)
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(nanoseconds: 120_000_000)
        return try DrawingGallery.image(of: window, scale: scale)
    }

    static func pixels(_ view: some View, size: CGSize, isDark: Bool) async throws -> Data {
        try data(await image(view, size: size, isDark: isDark, scale: 1))
    }

    /// Red, green, blue and alpha, row by row from the top.
    static func data(_ image: CGImage) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: try XCTUnwrap(context.data), count: image.width * image.height * 4)
    }
}
#endif
