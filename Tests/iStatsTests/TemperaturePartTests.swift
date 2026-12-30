#if DEBUG
import SwiftUI
import XCTest
@testable import iStatsCore
@testable import iStats

/// The Temperature picture. `CutawayPartTests` has the checks that hold for every part.
@MainActor
final class TemperaturePartTests: XCTestCase {
    private let laptop = MachineLayout.of(.macBookPro, hasBattery: true)
    private let mini = MachineLayout.of(.macMini, hasBattery: false)
    private let full = PictureStage.full(TemperatureArt.destination)
    private let families: [MachineFamily] = [.macBookPro, .macBookAir, .macMini, .macStudio, .iMac]

    private func item(_ name: String) throws -> GalleryCase {
        try XCTUnwrap(GalleryPart.temperature.cases.first { $0.name == name }, name)
    }

    // MARK: - Readings

    func testThePartWithTheHottestSensorIsShownFirst() throws {
        let reading = TemperatureReading(ThermalSample(sensors: [
            SensorReading(name: "CPU Performance Core 1", celsius: 58.4), SensorReading(name: "CPU Performance Core 2", celsius: 55),
            SensorReading(name: "GPU", celsius: 51), SensorReading(name: "Battery", celsius: .nan),
        ]), ranges: [.cpu: 47...71])
        XCTAssertEqual(reading.sensorCount, 3)
        XCTAssertEqual(reading.shown(nil, on: laptop), .cpu)
        XCTAssertEqual(reading.shown(.gpu, on: laptop), .gpu)
        XCTAssertEqual(reading.shown(.battery, on: laptop), .cpu, "It has no reading")
        XCTAssertEqual(reading.sentence(for: .cpu), "CPU, hottest of 3 sensors")
        XCTAssertEqual(reading.sentence(for: .gpu), "GPU, 1 sensor")
        XCTAssertEqual(reading.details(for: .cpu, .celsius), ["CPU Performance Core 1. 47° to 71° today.", "47° to 71° today."])
        XCTAssertEqual(reading.details(for: .cpu, .fahrenheit).last, "117° to 160° today.")
        XCTAssertEqual(reading.details(for: .gpu, .celsius), [])
    }

    func testAPartIsNotCalledTheHottestWhenAnotherSensorIs() {
        let reading = TemperatureReading.sensors([("CPU Package", 50), ("Ambient", 60)])
        XCTAssertEqual(reading.sentence(for: .cpu), "CPU, 1 sensor")
        let unnamed = TemperatureReading.sensors([("Ambient", 60), ("Palm Rest", 30)])
        XCTAssertNil(unnamed.shown(.cpu, on: laptop))
        XCTAssertEqual(unnamed.part(nil)?.celsius, 60)
        XCTAssertEqual(unnamed.sentence(for: nil), "Hottest of 2 sensors")
        XCTAssertNil(TemperatureReading.sensors([]).part(nil))
    }

    /// A Mac mini has no battery to show, whatever a sensor is called.
    func testOnlyPartsOfThisMacAreShown() {
        let reading = TemperatureReading.sensors([("Battery", 70), ("GPU", 40)])
        XCTAssertEqual(reading.shown(.battery, on: mini), .gpu)
        let art = HeatArt(MachineDrawing(mini), celsius: reading.celsius)
        XCTAssertEqual(art.celsius, [.gpu: 40])
    }

    func testTheLimitsAreThoseOfTheAlerts() {
        for source in MetricSource.allCases {
            let limits = TemperatureReading.Limits(for: source)
            XCTAssertLessThan(limits.warm, limits.hot)
            XCTAssertLessThan(StatusThresholds.temperature(celsius: limits.warm - 1, source: source), .warning)
            XCTAssertEqual(StatusThresholds.temperature(celsius: limits.warm, source: source), .warning)
            XCTAssertEqual(StatusThresholds.temperature(celsius: limits.hot, source: source), .critical)
        }
        XCTAssertEqual(TemperatureReading.Limits(for: .cpu).warm, 75, "As on the boards")
        XCTAssertEqual(TemperatureReading.Limits(for: .cpu).hot, 90)
    }

    // MARK: - Places

    func testScaleLabelsNeverTouch() {
        for unit in [Units.TemperatureUnit.celsius, .fahrenheit] {
            for source in MetricSource.allCases where source != .peak {
                let reading = TemperatureReading.all(50)
                let content = TemperatureContent(reading: reading, selected: source, unit: unit, layout: TemperatureLayout(full, of: laptop))
                let rects = content.scaleLabels.map(\.rect)
                XCTAssertGreaterThanOrEqual(rects[1].minX, rects[0].maxX + 7.9, "\(source)")
                XCTAssertGreaterThanOrEqual(rects[2].minX, rects[1].maxX + 7.9, "\(source)")
                XCTAssertLessThanOrEqual(rects[2].maxX, 398, "\(source)")
            }
        }
    }

    func testTheMarkerStaysOnTheScale() {
        let layout = TemperatureLayout(full, of: laptop)
        XCTAssertEqual(layout.marker(celsius: 58).x, 190)
        XCTAssertEqual(layout.marker(celsius: -20).x, 22)
        XCTAssertEqual(layout.marker(celsius: 140).x, 398)
    }

    /// Never squeezed: both directions have one scale. Nothing leaves the picture or reaches the headline.
    func testEveryMacFitsEveryScreen() {
        for family in families {
            let mac = MachineLayout.of(family, hasBattery: true)
            for step in 50...100 {
                let stage = full.low(CGFloat(step) / 100), layout = TemperatureLayout(stage, of: mac)
                let content = TemperatureContent(reading: .all(105), selected: nil, unit: .fahrenheit, layout: layout)
                let area = CGRect(x: 14, y: 45, width: 392, height: 278 * stage.scale + 2)
                XCTAssertTrue(area.contains(layout.machine.frame), "\(family) at \(step)")
                for item in content.items {
                    XCTAssertTrue(area.contains(item.pane.frame), "\(family) at \(step): \(item.source)")
                    let name = item.nameStyle.width(of: item.words.name), number = item.numberStyle.width(of: item.words.number ?? "")
                    switch item.shape {
                    case .line, .battery: XCTAssertLessThanOrEqual(name + number + 8, item.pane.frame.width, "\(family) at \(step): \(item.source)")
                    case .tall, .two: XCTAssertLessThanOrEqual(max(name, number) + 6, item.pane.frame.width, "\(family) at \(step): \(item.source)")
                    }
                }
                if layout.isList {
                    XCTAssertGreaterThanOrEqual(content.items[0].pane.frame.minX, layout.machine.frame.maxX + 8)
                    for (upper, lower) in zip(content.items, content.items.dropFirst()) {
                        XCTAssertGreaterThan(lower.pane.frame.minY, upper.pane.frame.maxY)
                    }
                }
            }
        }
    }

    func testAMissingFanLeavesItsPlaceEmpty() {
        XCTAssertEqual(MachineDrawing(laptop).fans.count, 2)
        XCTAssertEqual(MachineDrawing(laptop, fanCount: 1).fans, [laptop.fans[0]])
        XCTAssertEqual(MachineDrawing(laptop, fanCount: 0).fans, [])
        XCTAssertEqual(MachineDrawing(mini, fanCount: 4).fans.count, 1)
        XCTAssertNotEqual(MachineDrawing(laptop, fanCount: 1).id, MachineDrawing(laptop).id)
    }

    // MARK: - Heat

    func testHeatIsCalculatedOnlyWhenItCanBeSeen() async throws {
        let keeper = HeatKeeper(), machine = MachineDrawing(laptop)
        func request(_ cpu: Double, dark: Bool = false) -> HeatKeeper.Request {
            .init(art: HeatArt(machine, celsius: [.cpu: cpu, .gpu: 45, .memory: 40]), isDark: dark, pixels: 1)
        }
        func finish(_ next: HeatKeeper.Request) async throws {
            for _ in 0..<500 where keeper.isWaiting(for: next) { try await Task.sleep(nanoseconds: 10_000_000) }
            XCTAssertFalse(keeper.isWaiting(for: next))
        }
        keeper.show(request(50))
        try await finish(request(50))
        let first = try XCTUnwrap(keeper.image)
        XCTAssertEqual(first.width, 392)
        keeper.show(request(50.6))
        XCTAssertEqual(keeper.drawCount, 1)
        XCTAssertTrue(keeper.image === first)
        // A slow rise is compared with the picture, not with the reading before.
        keeper.show(request(51.1))
        XCTAssertEqual(keeper.drawCount, 2)
        // While one is drawn, a newer one replaces it.
        keeper.show(request(70))
        try await finish(request(70))
        XCTAssertEqual(keeper.drawCount, 3)
        XCTAssertFalse(keeper.image === first)
        keeper.show(request(70, dark: true))
        XCTAssertEqual(keeper.drawCount, 4)
        // The last sensor goes: no heat is left.
        let nothing = HeatKeeper.Request(art: HeatArt(machine, celsius: [:]), isDark: true, pixels: 1)
        keeper.show(nothing)
        try await finish(nothing)
        XCTAssertNil(keeper.image)
    }

    // MARK: - On screen

    func testVoiceOverReadsThePictureFromTheReadingDown() async throws {
        let part = GalleryPart.temperature
        let board = try await CutawayPartTests.spoken(item("board"), of: part)
        XCTAssertEqual(board, [
            "CPU, 58 degrees Celsius. CPU, hottest of 20 sensors. Performance cluster 1. 47° to 71° today.",
            "Heat map of your MacBook Pro, seen from above with the lid off",
            "CPU, 58 degrees Celsius", "GPU, 51 degrees Celsius", "Memory, 44 degrees Celsius", "Storage, 41 degrees Celsius", "Battery, 30 degrees Celsius",
            "CPU is warm from 75 degrees Celsius and hot from 90 degrees Celsius",
        ])
        let low = try await CutawayPartTests.spoken(item("low-mini"), of: part)
        XCTAssertEqual(low.count, 7, "The parts of the small Mac are not read a second time: \(low)")
        let one = try await CutawayPartTests.spoken(item("one"), of: part)
        XCTAssertTrue(one.contains("CPU, no reading"))
        XCTAssertTrue(one.contains("Power supply, no sensor"))
        let pro = try await CutawayPartTests.spoken(item("mac-pro"), of: part)
        XCTAssertTrue(pro.contains("Heat map of your Mac Pro, seen from above with the lid off"))
    }

    private struct Clickable: View {
        @ObservedObject var choice: Choice
        let mac: MachineLayout
        let stage: PictureStage
        var body: some View {
            TemperaturePicture(reading: .sensors([("CPU", 58), ("GPU", 51), ("Battery", 30)]), mac: mac, stage: stage, selected: $choice.source, cache: PictureCache())
        }
    }
    private final class Choice: ObservableObject { @Published var source: MetricSource? }

    func testAClickSelectsAPartWithAReading() async throws {
        for stage in [full, full.low(0.5)] {
            let choice = Choice(), size = CGSize(width: 420, height: 430)
            let window = DrawingGallery.window(Clickable(choice: choice, mac: laptop, stage: stage), size: size, isDark: false, scale: 1)
            defer { window.close() }
            try await DrawingGallery.waitForPicture(in: window)
            let content = TemperatureContent(reading: .all(50), selected: nil, unit: .celsius, layout: TemperatureLayout(stage, of: laptop))
            func click(_ source: MetricSource, onMac: Bool = false) async throws {
                let item = try XCTUnwrap(content.items.first { $0.source == source }), place = onMac ? item.place : item.button
                // Away from the middle, where the battery has its name.
                let point = NSPoint(x: place.minX + 6, y: size.height - place.maxY + 6)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let event = try XCTUnwrap(NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                    window.sendEvent(event)
                }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            try await click(.battery)
            XCTAssertEqual(choice.source, .battery)
            try await click(.gpu, onMac: true)
            XCTAssertEqual(choice.source, .gpu)
            try await click(.memory)
            XCTAssertEqual(choice.source, .gpu, "Memory has no reading")
        }
    }

    /// Time of the fixed layers and of one new reading, in milliseconds. It means something only on a Mac at rest.
    func testDrawingTimes() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_PART_TIMES"] != nil else { throw XCTSkip("Set ISTATS_PART_TIMES=1") }
        func time(_ work: () -> Void) -> String {
            let times = (0..<30).map { _ -> Double in
                let start = DispatchTime.now().uptimeNanoseconds
                work()
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            }.sorted()
            return String(format: "median %.1f, slowest %.1f", times[15], times[29])
        }
        for family in families {
            let layout = TemperatureLayout(full, of: .of(family, hasBattery: true)), art = TemperatureArt(layout: layout)
            let heat = HeatArt(layout.machine, celsius: TemperatureReading.board(family).celsius)
            let content = TemperatureContent(reading: .board(family), selected: nil, unit: .celsius, layout: layout)
            let marker = content.marker(isPaused: false), area = TemperatureMarker.area(layout)
            for scale in [1, 2] as [CGFloat] {
                print("TIMES \(family) \(Int(scale))x, fixed layers: \(time { [true, false].forEach { back in _ = Painter.image(size: full.size, scale: scale, isDark: true, isOpaque: back) { back ? art.drawBack($0) : art.drawFront($0) } } })")
                print("TIMES \(family) \(Int(scale))x, heat (background): \(time { _ = heat.image(pixels: scale, isDark: true) })")
                print("TIMES \(family) \(Int(scale))x, panes: \(time { _ = Painter.image(size: TemperatureTags.area.size, scale: scale, isDark: true, isOpaque: false) { TemperatureTags(tags: content.tags).draw(with: $0) } })")
                print("TIMES \(family) \(Int(scale))x, marker: \(time { _ = Painter.image(size: area.size, scale: scale, isDark: true, isOpaque: false) { marker?.draw(with: $0) } })")
            }
        }
    }
}
#endif
