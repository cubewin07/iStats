#if DEBUG
import SwiftUI
import XCTest
@testable import iStatsCore
@testable import iStats

/// The Memory and GPU pictures. `CutawayPartTests` has the checks that hold for every part.
@MainActor
final class MemoryGPUPartTests: XCTestCase {

    // MARK: - VoiceOver

    func testMemoryAndGPUAreReadInOrder() async throws {
        let expected: [String: [String]] = [
            "memory": ["Memory, 23.4 GB. Pressure is normal. In use, out of 36 GB.", "Apps, 15.8 GB", "Wired, 3.9 GB",
                       "Compressed, 3.7 GB", "Cached files, 8.1 GB", "Free, 4.5 GB", "In total, 36 GB"],
            "gpu": ["GPU, 22 percent. Light work, drawing 4.6 W. Below is the last minute.", "Tiler, sorts shapes, 8 percent",
                    "Renderer, fills pixels, 19 percent", "Display, 2 screens", "Power, 4.6 W", "Temperature, 51°", "Memory, 2.1 of 27 GB"],
        ]
        for part in [GalleryPart.memory, .gpu] {
            let labels = try XCTUnwrap(expected[part.name])
            let item = try XCTUnwrap(part.cases.first { $0.name == "board" })
            let spoken = try await CutawayPartTests.spoken(item, of: part)
            XCTAssertEqual(spoken, labels, part.name)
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

    func testPausedPicturesAreDimmedLikeTheProcessor() {
        for isDark in [false, true] { XCTAssertEqual(Painter.pausedStrength(isDark: isDark), CoreMinutes.pausedStrength(isDark: isDark)) }
    }

    func testALowScreenHasFewerRows() {
        XCTAssertEqual(GPULive.fitted(.init(renderer: 12, tiler: 1), rows: 7), .init(renderer: 6, tiler: 1))
        XCTAssertEqual(GPULive.fitted(.init(renderer: 5, tiler: 2), rows: 7), .init(renderer: 3, tiler: 1))
        XCTAssertEqual(GPULive.fitted(.init(renderer: 0, tiler: 1), rows: 7), .init(renderer: 0, tiler: 1))
        XCTAssertEqual(GPULive.fitted(.empty, rows: 7), .empty)
    }

    func testOnlyTheHeadlineStaysOnOtherTabs() async throws {
        var memory = PictureStage.full(MemoryArt.destination), gpu = PictureStage.full(GPUArt.destination)
        memory.showsDrawing = false
        gpu.showsDrawing = false
        for (part, view) in [
            (GalleryPart.memory, AnyView(MemoryPicture(reading: nil, stage: memory, selected: .constant(nil), cache: PictureCache()))),
            (GalleryPart.gpu, AnyView(GPUPicture(reading: nil, stage: gpu, cache: PictureCache()))),
        ] {
            let window = DrawingGallery.window(view, size: part.size, isDark: false, scale: 1)
            defer { window.close() }
            try await DrawingGallery.waitForPicture(in: window)
            XCTAssertTrue(DrawingGallery.views(PictureLiveView.self, in: window.contentView).isEmpty, part.name)
        }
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
        XCTAssertEqual(MemoryReading.text(0), "0 GB")
        XCTAssertEqual(GPUReading.memory(gigabyte * 21 / 10, of: gigabyte * 27), "2.1 of 27 GB")
        XCTAssertEqual(GPUReading.memory(gigabyte / 2, of: gigabyte * 27), "512 MB of 27 GB")
        XCTAssertEqual(GPUReading.memory(gigabyte, of: nil), "1.0 GB")
    }

    /// Time of the fixed layers and of one new reading, in milliseconds. It means something only on a Mac at rest.
    func testDrawingTimes() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_PART_TIMES"] != nil else { throw XCTSkip("Set ISTATS_PART_TIMES=1") }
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
        let packages = MemoryArt(stage: .full(MemoryArt.destination)), screen = GPUArt(screens: 2, stage: .full(GPUArt.destination))
        for scale in [1, 2] as [CGFloat] {
            for isDark in [false, true] {
                func draw(_ size: CGSize, opaque: Bool, _ work: (Painter) -> Void) {
                    XCTAssertNotNil(Painter.image(size: size, scale: scale, isDark: isDark, isOpaque: opaque, draw: work))
                }
                func live(_ area: CGRect, _ work: (Painter) -> Void) {
                    draw(area.size, opaque: false) { $0.context.translateBy(x: -area.minX, y: -area.minY); work($0) }
                }
                let name = "\(Int(scale))x \(isDark ? "dark" : "light")"
                print("TIMES memory fixed \(name): " + time { draw(packages.stage.size, opaque: true, packages.drawBack); draw(packages.stage.size, opaque: false, packages.drawFront) })
                print("TIMES memory live \(name): " + time { live(packages.liveArea) { memory.draw(packages, with: $0) } })
                print("TIMES gpu fixed \(name): " + time { draw(screen.stage.size, opaque: true, screen.drawBack) })
                print("TIMES gpu live \(name): " + time { live(screen.liveArea) { GPULive(columns: columns).draw(screen, with: $0) } })
            }
        }
    }
}
#endif
