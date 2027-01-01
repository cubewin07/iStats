import CoreGraphics
import XCTest
@testable import iStatsCore

final class HeatFieldTests: XCTestCase {
    private let size = CGSize(width: 392, height: 277)
    private let layouts = [
        MachineLayout.macBookPro, .macBookAir, .iMac, .macMini, .macStudio
    ]
    private func field(_ readings: [HeatReading], surroundings: [HeatReading] = []) -> HeatField? {
        HeatField(readings: readings, surroundings: surroundings, size: size, spread: 60)
    }

    /// The highest value on a 2 point grid over the case.
    private func highest(_ field: HeatField) -> Double {
        var highest = -Double.infinity
        for x in stride(from: 0, through: field.size.width, by: 2) {
            for y in stride(from: 0, through: field.size.height, by: 2) {
                highest = max(highest, field.celsius(at: CGPoint(x: x, y: y)))
            }
        }
        return highest
    }

    private func assertMeets(
        _ readings: [HeatReading], _ field: HeatField, _ message: String = "", line: UInt = #line
    ) {
        for reading in readings {
            XCTAssertEqual(field.celsius(at: reading.point), reading.celsius, accuracy: 1, message, line: line)
        }
        XCTAssertLessThanOrEqual(highest(field), readings.map(\.celsius).max() ?? 0, message, line: line)
    }

    /// Inside by the nonzero rule, as the bands are filled.
    private func isInside(_ point: CGPoint, _ rings: [[CGPoint]]) -> Bool {
        var winding = 0
        for ring in rings {
            for (index, from) in ring.enumerated() {
                let to = ring[(index + 1) % ring.count]
                let side = (to.x - from.x) * (point.y - from.y) - (point.x - from.x) * (to.y - from.y)
                if from.y <= point.y, to.y > point.y, side > 0 { winding += 1 }
                if from.y > point.y, to.y <= point.y, side < 0 { winding -= 1 }
            }
        }
        return winding != 0
    }

    // MARK: - Field

    func testOneSensor() throws {
        let reading = HeatReading(x: 170, y: 60, celsius: 60)
        let field = try XCTUnwrap(field([reading]))
        assertMeets([reading], field)
        XCTAssertEqual(field.celsius(at: .zero), HeatField.edgeCelsius, accuracy: 1)
        let near = field.celsius(at: CGPoint(x: 200, y: 60)), far = field.celsius(at: CGPoint(x: 280, y: 60))
        XCTAssertGreaterThan(near, far)
    }

    func testAllEqual() throws {
        for celsius in [15.0, 27, 45, 100] {
            for layout in layouts {
                let values = Dictionary(uniqueKeysWithValues: layout.parts.map { ($0.source, celsius) })
                let field = try XCTUnwrap(layout.heatField(celsius: values))
                assertMeets(readings(layout, values), field, "\(layout.family) at \(celsius)")
            }
        }
    }

    func testNoSensors() {
        XCTAssertNil(field([]))
        XCTAssertNil(field([HeatReading(x: 10, y: 10, celsius: .nan)]))
        XCTAssertNil(MachineLayout.macMini.heatField(celsius: [:]))
        XCTAssertNil(MachineLayout.macMini.heatField(celsius: [.battery: 40]), "A mini has no battery")
    }

    func testTwoCloseTogether() throws {
        for gap in [2.0, 6, 14, 16, 40] {
            let readings = [HeatReading(x: 170, y: 60, celsius: 80), HeatReading(x: 170 + gap, y: 60, celsius: 40)]
            let field = try XCTUnwrap(field(readings))
            assertMeets(readings, field, "\(gap) apart")
            XCTAssertLessThan(field.celsius(at: CGPoint(x: 170, y: 240)), 45, "\(gap) apart: no heat far away")
        }
    }

    func testTheHotterOfTwoAtTheSamePlaceCounts() throws {
        let field = try XCTUnwrap(field([
            HeatReading(x: 170, y: 60, celsius: 40), HeatReading(x: 170, y: 60, celsius: 55)
        ]))
        XCTAssertEqual(field.celsius(at: CGPoint(x: 170, y: 60)), 55, accuracy: 0.01)
    }

    func testEveryMacMeetsItsReadings() throws {
        let extremes: [[MetricSource: Double]] = [
            [.cpu: 104, .gpu: 45, .memory: 50, .ssd: 38, .battery: 30],
            [.cpu: 35, .gpu: 34, .memory: 33, .ssd: 60, .battery: 41],
            [.cpu: 98, .gpu: 101, .memory: 40, .ssd: 90, .battery: 25],
            [.cpu: 18, .gpu: 17, .memory: 17, .ssd: 16, .battery: 15],
            [.cpu: 70], [.gpu: 60, .ssd: 30]
        ]
        for layout in layouts {
            for values in extremes + [layout.drawnCelsius] {
                let field = try XCTUnwrap(layout.heatField(celsius: values))
                assertMeets(readings(layout, values), field, "\(layout.family) \(values)")
            }
        }
    }

    /// The heat pipe beside a cool GPU stays about as warm as the GPU, however hot the CPU is.
    func testSurroundingsFollowTheNearestSensor() throws {
        let values: [MetricSource: Double] = [.cpu: 100, .gpu: 60, .memory: 55, .ssd: 45, .battery: 34]
        let field = try XCTUnwrap(MachineLayout.macBookPro.heatField(celsius: values))
        XCTAssertLessThan(field.celsius(at: CGPoint(x: 290, y: 60)), 62)
        XCTAssertLessThan(field.celsius(at: CGPoint(x: 332, y: 60)), 50)
    }

    /// Values of `field` in `art.js` for the approved boards, at places without a sensor.
    func testLooksLikeTheApprovedDrawing() throws {
        let places = [(0.25, 0.25), (0.5, 0.25), (0.75, 0.6), (0.5, 0.9)]
        let drawn: [MachineFamily: [Double]] = [
            .macBookPro: [42.548, 56.616, 31.656, 29.400], .macBookAir: [47.230, 49.088, 30.271, 28.181],
            .iMac: [27.509, 28.528, 36.221, 38.200], .macMini: [31.456, 32.003, 34.973, 34.702],
            .macStudio: [33.562, 36.263, 44.399, 41.330]
        ]
        for layout in layouts {
            let field = try XCTUnwrap(layout.heatField(celsius: layout.drawnCelsius))
            for (place, expected) in zip(places, drawn[layout.family] ?? []) {
                let point = CGPoint(x: place.0 * layout.size.width, y: place.1 * layout.size.height)
                XCTAssertEqual(field.celsius(at: point), expected, accuracy: 1, "\(layout.family) \(place)")
            }
        }
    }

    // MARK: - Contours

    func testContoursAreClosedAndLieOnTheirTemperature() throws {
        for layout in layouts {
            let field = try XCTUnwrap(layout.heatField(celsius: layout.drawnCelsius))
            let contours = field.contours()
            XCTAssertFalse(contours.bands.isEmpty)
            let inside = CGRect(origin: .zero, size: layout.size)
            for contour in contours.bands + contours.lines {
                XCTAssertFalse(contour.rings.isEmpty, "\(layout.family) \(contour.celsius)")
                for ring in contour.rings {
                    XCTAssertGreaterThanOrEqual(ring.count, 3)
                    for (index, point) in ring.enumerated() {
                        let next = ring[(index + 1) % ring.count]
                        XCTAssertLessThanOrEqual(hypot(next.x - point.x, next.y - point.y), 7 * 2.0.squareRoot() + 1e-6)
                        if inside.contains(point) {
                            XCTAssertEqual(field.celsius(at: point), contour.celsius, accuracy: 1)
                        }
                    }
                }
            }
        }
    }

    func testBandsCoverWhatIsWarmer() throws {
        let layout = MachineLayout.macBookPro
        let field = try XCTUnwrap(layout.heatField(celsius: MachineLayout.macBookPro.drawnCelsius))
        for band in field.contours().bands {
            for x in stride(from: 3.0, to: 392, by: 11) {
                for y in stride(from: 3.0, to: 277, by: 11) {
                    let point = CGPoint(x: x, y: y), celsius = field.celsius(at: point)
                    guard abs(celsius - band.celsius) > 1 else { continue }
                    XCTAssertEqual(isInside(point, band.rings), celsius > band.celsius, "\(band.celsius) at \(x), \(y)")
                }
            }
        }
    }

    /// The rings close outside the case, so no closing line shows along its edge.
    func testContoursDoNotRunAlongTheEdge() throws {
        let field = try XCTUnwrap(field([HeatReading(x: 0, y: 140, celsius: 60)]))
        let line = try XCTUnwrap(field.contours().lines.first { $0.celsius == 43 })
        let leftmost = line.rings.joined().map(\.x).min() ?? 0
        XCTAssertLessThan(leftmost, -7)
        XCTAssertGreaterThan(leftmost, -14.001)
    }

    /// On a hot iMac a small ring stood at the left speaker.
    func testNoLineSurroundsAPlaceWithoutASensor() throws {
        for mac in layouts {
            for cpu in stride(from: 50.0, through: 108, by: 4) {
                let celsius: [MetricSource: Double] = [.cpu: cpu, .gpu: cpu * 0.92, .memory: cpu * 0.75, .ssd: cpu * 0.68, .battery: 44]
                let field = try XCTUnwrap(mac.heatField(celsius: celsius)), lines = field.contours().lines
                XCTAssertTrue(lines.contains { !$0.rings.isEmpty }, "\(mac.family) \(cpu)")
                for ring in lines.flatMap(\.rings) {
                    let xs = ring.map(\.x), ys = ring.map(\.y)
                    let box = CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0, width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
                    XCTAssertTrue(mac.parts.contains { box.contains($0.center) }, "\(mac.family) \(cpu): \(box)")
                }
            }
        }
    }

    func testLevels() throws {
        let field = try XCTUnwrap(MachineLayout.macBookPro.heatField(celsius: MachineLayout.macBookPro.drawnCelsius))
        let contours = field.contours()
        XCTAssertEqual(contours.bands.map(\.celsius), stride(from: 28, to: 58, by: 1.25).map { $0 })
        XCTAssertEqual(contours.lines.map(\.celsius), [33, 38, 43, 48, 53])
    }

    func testBandsEndWithTheColoursButLinesGoOn() throws {
        let field = try XCTUnwrap(MachineLayout.macBookPro.heatField(celsius: [.cpu: 100]))
        let contours = field.contours()
        let last = try XCTUnwrap(contours.bands.last).celsius + HeatField.bandColorOffset
        XCTAssertGreaterThanOrEqual(last, 70)
        XCTAssertLessThan(last, 70 + HeatField.bandStep)
        for dark in [false, true] {
            XCTAssertEqual(CutawayPalette.heatStops(dark: dark).last?.celsius, HeatField.lastColorCelsius)
        }
        XCTAssertEqual(contours.lines.last?.celsius, 98)
    }

    func testAColdMacHasNoContours() throws {
        let field = try XCTUnwrap(MachineLayout.macMini.heatField(celsius: [.cpu: 20, .gpu: 20]))
        XCTAssertEqual(field.contours(), HeatContours(bands: [], lines: []))
    }

    // MARK: - When to calculate again

    func testUpdatesOnlyWhenASensorMovedByADegree() {
        let drawn: [MetricSource: Double] = [.cpu: 50.1, .gpu: 40]
        XCTAssertFalse(HeatField.needsUpdate(drawn: drawn, now: drawn))
        XCTAssertFalse(HeatField.needsUpdate(drawn: drawn, now: [.cpu: 51, .gpu: 39.1]))
        XCTAssertTrue(HeatField.needsUpdate(drawn: drawn, now: [.cpu: 51.1, .gpu: 40]))
        XCTAssertTrue(HeatField.needsUpdate(drawn: drawn, now: [.cpu: 50.1, .gpu: 39]))
        XCTAssertTrue(HeatField.needsUpdate(drawn: drawn, now: [.cpu: 50.1]), "a sensor went")
        XCTAssertTrue(HeatField.needsUpdate(drawn: drawn, now: [.cpu: 50.1, .ssd: 40]), "another sensor")
        XCTAssertTrue(HeatField.needsUpdate(drawn: drawn, now: [.cpu: 50.1, .gpu: .nan]), "a reading failed")
        XCTAssertFalse(HeatField.needsUpdate(drawn: [MetricSource: Double](), now: [:]))
    }

    private func readings(_ layout: MachineLayout, _ values: [MetricSource: Double]) -> [HeatReading] {
        layout.parts.compactMap { part in
            values[part.source].map { HeatReading(x: part.center.x, y: part.center.y, celsius: $0) }
        }
    }
}
