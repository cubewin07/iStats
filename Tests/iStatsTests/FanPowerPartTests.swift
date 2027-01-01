#if DEBUG
import SwiftUI
import XCTest
@testable import iStatsCore
@testable import iStats

/// The Fans picture and Power without a battery. `CutawayPartTests` has the checks that hold for every part.
@MainActor
final class FanPowerPartTests: XCTestCase {
    private typealias Reading = FanPictureReading
    private let full = PictureStage.full(FanArt.destination)
    private let power = PictureStage.full(PowerArt.destination, hasBattery: false)

    // MARK: - Fans

    func testTheWordsBelowThePicture() {
        let board = Reading.board(isLoud: false)
        XCTAssertEqual(board.words(pointedAt: nil, isPaused: false, unit: .celsius), .init(lead: "Now, at 58°:", speed: "2,490 RPM", zone: "Quiet"))
        XCTAssertEqual(board.words(pointedAt: 75, isPaused: false, unit: .celsius), .init(lead: "If it reaches 75°:", speed: "about 4,200 RPM", zone: "You can hear them"))
        XCTAssertEqual(board.words(pointedAt: nil, isPaused: true, unit: .fahrenheit)?.lead, "Last, at 136°:")
        XCTAssertEqual(Reading.board(isLoud: true).words(pointedAt: nil, isPaused: false, unit: .celsius)?.zone, "Loud")
        XCTAssertNil(Reading.learned([], at: 50, seen: nil).words(pointedAt: nil, isPaused: false, unit: .celsius))
    }

    /// The dashed part is an estimate, for a heat that was never seen and while learning. It can be pointed at, and says "about".
    func testPointingAtTheEstimate() {
        for fan in [Reading.fan("Fan", 2400), Reading.fan("Fan", 2400, nil)] {
            for seen in [42.0...78, nil] as [ClosedRange<Double>?] {
                let words = Reading.learned([fan], at: 61, seen: seen).words(pointedAt: 90, isPaused: false, unit: .celsius)
                XCTAssertEqual(words?.lead, "If it reaches 90°:")
                XCTAssertTrue(words?.speed.hasPrefix("about ") ?? false, words?.speed ?? "-")
                XCTAssertEqual(words?.zone, "Loud")
            }
        }
    }

    func testTheSentenceIsBrokenInTwo() {
        func lines(_ reading: Reading) -> [String] { [reading.sentence.first] + reading.sentence.second.prefix(1) }
        XCTAssertEqual(lines(.board(isLoud: false)), ["Quiet, and normal", "at this heat."])
        XCTAssertEqual(lines(.board(isLoud: true)), ["Loud, after 6 hot", "minutes of Xcode."])
        XCTAssertEqual(lines(.learned([Reading.fan("Fan", 2400)], at: 61, seen: nil)), ["Learning how your", "fans react."])
        XCTAssertEqual(lines(.learned([Reading.fan("Fan", 2400)], at: nil, seen: 40...90)), ["Quiet.", "The heat is not known."])
        XCTAssertEqual(lines(.learned([Reading.fan("Fan", 0)], at: 40, seen: 40...90)), ["The fan stands still."])
        XCTAssertEqual(lines(.learned([Reading.fan("Fan", 3400)], at: 70, seen: 40...90)), ["You can hear it,", "and normal at this heat."])
    }

    /// Left and right fans of a MacBook Pro differ a little in what they can do.
    func testTheSentenceAndThePictureAgreeOnTheZone() {
        for rpm in stride(from: 1200, through: 6000, by: 50) {
            let reading = Reading.learned([Reading.fan("Left Fan", rpm, 1200...5600), Reading.fan("Right Fan", rpm - 100, 1200...6100)], at: 60, seen: nil)
            let zone = reading.words(pointedAt: nil, isPaused: false, unit: .celsius)?.zone ?? "?"
            XCTAssertTrue(reading.sentence.spoken.hasPrefix(zone + "."), "\(rpm): \(zone), \(reading.sentence.spoken)")
        }
    }

    func testTheMarkerSitsOnTheCurveAndTheNumberIsTheReading() throws {
        let reading = Reading.learned([Reading.fan("Fan", 6000)], at: 60, seen: 40...90), layout = FanLayout(full, reading.plot)
        let marker = try XCTUnwrap(reading.marker(layout)), usual = try XCTUnwrap(reading.plot.speed(at: 60)).rpm
        XCTAssertEqual(marker.y, layout.y(share: reading.plot.height(rpm: usual)), accuracy: 0.01)
        XCTAssertNotEqual(marker.y, layout.y(share: reading.plot.height(rpm: 6000)), accuracy: 20)
        XCTAssertEqual(reading.words(pointedAt: nil, isPaused: false, unit: .celsius)?.speed, "6,000 RPM")
        XCTAssertNil(Reading.learned([Reading.fan("Fan", 6000)], at: nil, seen: 40...90).marker(layout))
        // Hotter than the scale: at its end.
        XCTAssertEqual(try XCTUnwrap(Reading.learned([Reading.fan("Fan", 6000)], at: 112, seen: 40...90).marker(layout)).x, 400, accuracy: 0.01)
    }

    /// The fans of a real Mac at rest speed, standing, loud, past their range, and without one. The zones are where the board has them, an
    /// idle fan is where the board's curve begins, and nothing leaves the picture.
    func testThePictureOfRealFans() throws {
        let mac = 2_317...7_826
        for (name, rpm, range, heat) in [
            ("idle", 2_317, mac, 58), ("rest", 0, mac, 41), ("loud", 7_400, mac, 92), ("past", 8_300, mac, 97), ("no range", 2_400, nil, 61), ("fast without range", 9_000, nil, 90),
        ] as [(String, Int, ClosedRange<Int>?, Double)] {
            for seen in [heat - 8...heat + 2, nil] as [ClosedRange<Double>?] {
                let reading = Reading.learned([Reading.fan("Fan", rpm, range)], at: heat, seen: seen, speed: { _ in Double(rpm) }), layout = FanLayout(full, reading.plot)
                XCTAssertEqual(layout.y(share: layout.loud), 177, accuracy: 0.01, name)
                XCTAssertEqual(layout.y(share: layout.audible), 224, accuracy: 0.01, name)
                let marker = try XCTUnwrap(reading.marker(layout))
                XCTAssertEqual(marker.y, layout.y(share: reading.plot.height(rpm: Double(rpm))), accuracy: 2, "\(name): the marker agrees with the reading")
                for celsius in stride(from: 25.0, through: 105, by: 1) {
                    let speed = try XCTUnwrap(reading.plot.speed(at: celsius)).rpm, y = reading.point(celsius, speed, layout).y
                    XCTAssertTrue((130...308).contains(y), "\(name): \(y) at \(celsius)")
                }
            }
        }
        let idle = Reading.learned([Reading.fan("Fan", 2_317, mac)], at: 58, seen: 48...66, speed: { _ in 2_317 }), layout = FanLayout(full, idle.plot)
        XCTAssertEqual(try XCTUnwrap(idle.marker(layout)).y, 318 - 1_350.0 / 6_000 * 188, accuracy: 0.1, "The board's slowest speed")
    }

    func testPointingCoversTheScale() {
        XCTAssertEqual(FanLayout.celsius(atX: 0), 30)
        XCTAssertEqual(FanLayout.celsius(atX: 380), 100)
        XCTAssertEqual(FanLayout.celsius(atX: -10), 30)
        XCTAssertEqual(FanLayout.x(58), 172, accuracy: 0.01, "As on the board")
    }

    func testTheNamesOfTheZonesNeverTouch() {
        for scale in [0.5, 0.6, 0.8, 1] as [CGFloat] {
            for range in [1200...7200, 1000...2000, 0...4000, 2500...13_600, 1900...2300] {
                let layout = FanLayout(full.low(scale), Reading.learned([Reading.fan("Fan", 2000, range)], at: 60, seen: nil).plot)
                let tops = [FanNoiseZone.loud, .audible, .quiet].map { layout.zone($0).minY }
                XCTAssertGreaterThanOrEqual(tops[1] - tops[0], 14.9, "\(scale) \(range)")
                XCTAssertGreaterThanOrEqual(tops[2] - tops[1], 14.9, "\(scale) \(range)")
                XCTAssertGreaterThanOrEqual(tops[0], 114, "\(scale) \(range): below the headline")
                XCTAssertLessThanOrEqual(tops[2] + 16, layout.words.minY + 4, "\(scale) \(range)")
            }
        }
    }

    func testTheRingShowsTheShareOfTheRange() {
        XCTAssertEqual(Reading.boardFans(isLoud: false).map(FanGauge.words), ["21% of range", "25% of range"])
        XCTAssertEqual(Reading.boardFans(isLoud: true).map(FanGauge.words), ["79% of range", "83% of range"])
        XCTAssertEqual(FanGauge.words(Reading.fan("Fan", 0)), "Standing still")
        XCTAssertEqual(FanGauge.words(Reading.fan("Fan", 2000, nil)), "Range unknown")
        XCTAssertEqual(FanGauge.share(Reading.fan("Fan", 9000)), 100)
        XCTAssertEqual(FanGauge.share(Reading.fan("Fan", 0)), 0)
    }

    func testCardsStayApartAndInside() {
        for count in 1...6 {
            let frames = (0..<count).map { FanCards.frame($0, of: count) }
            for (index, frame) in frames.enumerated() {
                XCTAssertLessThanOrEqual(frame.maxX, 392)
                XCTAssertLessThanOrEqual(frame.maxY, FanCards.height(count: count))
                for other in frames.dropFirst(index + 1) { XCTAssertFalse(frame.intersects(other)) }
            }
        }
    }

    func testWithoutFansTheHottestPartIsNamed() throws {
        let layout = FanlessLayout(.full(FanArt.destination, hasFans: false), of: .of(.macBookAir, hasBattery: true))
        let tag = try XCTUnwrap(FanlessTag(.board(.macBookAir), layout, unit: .celsius, isPaused: false))
        XCTAssertEqual(tag.text, "CPU 52°")
        XCTAssertEqual(tag.rect.minX, 124, accuracy: 1.5, "As on the board")
        XCTAssertEqual(tag.rect.minY, 169, accuracy: 0.5)
        XCTAssertNil(FanlessTag(nil, layout, unit: .celsius, isPaused: false))
        XCTAssertNil(FanlessTag(.sensors([]), layout, unit: .celsius, isPaused: false))
    }

    /// The label may not leave the panel, whatever part is hot on whatever Mac.
    func testTheFanlessPictureFitsEveryMacAndScreen() {
        for family in [MachineFamily.macBookPro, .macBookAir, .macMini, .macStudio, .iMac, .unknown] {
            for scale in [0.5, 0.8, 1] as [CGFloat] {
                let stage = PictureStage.full(FanArt.destination, hasFans: false).low(scale), layout = FanlessLayout(stage, of: .of(family, hasBattery: true))
                XCTAssertLessThanOrEqual(layout.machine.frame.maxY, stage.height, "\(family) \(scale)")
                for part in layout.machine.layout.parts {
                    let tag = layout.tag(part.source, text: "\(part.source.displayName) 105°")
                    XCTAssertTrue(CGRect(x: 14, y: 116, width: 392, height: stage.height - 116).contains(tag ?? .null), "\(family) \(scale) \(part.source)")
                }
            }
        }
    }

    // MARK: - Power

    func testMissingWattsAreNeverZero() {
        let noGPU = PowerReading.board(gpu: false)
        XCTAssertNil(noGPU.current.parts[.gpu])
        XCTAssertEqual(noGPU.current.parts[.rest] ?? 0, 5.5, accuracy: 0.001, "It is part of the rest")
        XCTAssertEqual(PowerReading.text(nil), "—")
        XCTAssertEqual(PowerPicture.missing(.gpu, noGPU.current), "no reading, counted in the rest")

        let noTotal = PowerReading.level(nil, cpu: 7.1, gpu: 1.4)
        XCTAssertNil(noTotal.current.total)
        XCTAssertEqual(noTotal.current.parts, [.cpu: 7.1, .gpu: 1.4], "The rest cannot be known")
        XCTAssertEqual(noTotal.sentence(pointing: false, hasTotal: false), "The total is not known.")
        XCTAssertEqual(PowerReading.text(0), "0.0 W", "A real zero stays one")
    }

    func testPointingShowsTheStoredReading() {
        let reading = PowerReading.board(without: 20..<32), end = reading.now.timeIntervalSince1970
        XCTAssertEqual(reading.values(at: nil).total ?? 0, 12.6, accuracy: 0.001)
        XCTAssertEqual(reading.values(at: reading.moments[3].timestamp).total, reading.moments[3].shares.totalWatts)
        XCTAssertEqual(reading.values(at: end - 33 * 60), .init(), "Nothing was recorded then")
        XCTAssertEqual(PowerPicture.moment(end - 18 * 60, reading, isPaused: false), "18 min ago")
        XCTAssertEqual(PowerPicture.moment(end, reading, isPaused: false), "Now")
        XCTAssertFalse(PowerPicture.isShown(end - 7200, reading), "Another chart may show older moments")
    }

    func testTheRangeOfTheDay() {
        XCTAssertEqual(PowerReading.board().details(hasTotal: true), ["Between 6 and 41 W today.", "6 to 41 W today."])
        XCTAssertEqual(PowerReading.board(day: 12.2...12.4).details(hasTotal: true), ["About 12 W today."])
        XCTAssertEqual(PowerReading.board(day: nil).details(hasTotal: true), [])
    }

    func testPowerFitsLowScreens() {
        for scale in [0.5, 0.7, 0.71, 0.9, 1] as [CGFloat] {
            let layout = PowerLayout(power.low(scale))
            XCTAssertGreaterThan(layout.chart.minY, layout.card(.cpu).maxY)
            XCTAssertGreaterThan(layout.plot.height, 25, "\(scale)")
            XCTAssertLessThan(layout.chart.maxY, layout.axis.minY)
            for part in PowerPart.allCases { XCTAssertTrue(layout.card(part).contains(layout.name(part).union(layout.number(part))), "\(scale)") }
        }
    }

    // MARK: - VoiceOver

    func testVoiceOverReadsFromTopToBottom() async throws {
        func spoken(_ part: GalleryPart, _ name: String) async throws -> [String] {
            try await CutawayPartTests.spoken(XCTUnwrap(part.cases.first { $0.name == name }), of: part)
        }
        let fans = try await spoken(.fans, "board")
        // The last one is the value of the chart.
        XCTAssertEqual(fans, ["Fastest fan, 2,490 RPM. Quiet, and normal at this heat.", "Fan speed against heat", "Now, at 58 degrees, 2,490 RPM. Quiet"])
        let cards = try await spoken(.fanCards, "board")
        XCTAssertEqual(cards.suffix(2), ["Left fan, 2,310 RPM, 21% of range", "Right fan, 2,490 RPM, 25% of range"])
        let none = try await spoken(.fanless, "board")
        XCTAssertEqual(none.first, "No fans. This Mac is always silent. Its case carries the heat away.")
        XCTAssertEqual(none.last, "Hottest part: CPU, 52 degrees Celsius")
        let power = try await spoken(.power, "no-gpu")
        XCTAssertEqual(power.prefix(4), [
            "Power, 12.6 watts. What your Mac is using.. Between 6 and 41 W today.", "CPU, 7.1 watts", "GPU, no reading, counted in the rest", "The rest, 5.5 watts",
        ])
        XCTAssertTrue(power.dropLast().last?.hasPrefix("Power over the last hour, from ") ?? false, "\(power)")
        XCTAssertEqual(power.last, "now 12.6 watts")
    }

    // MARK: - On request

    /// `ISTATS_PART_TIMES=1 swift test -c release --filter FanPowerPartTests/testDrawingTimes`
    func testDrawingTimes() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_PART_TIMES"] != nil else { throw XCTSkip("Set ISTATS_PART_TIMES=1") }
        func time(_ name: String, _ scale: CGFloat, _ size: CGSize, isOpaque: [Bool] = [false], _ draw: (Bool, Painter) -> Void) {
            let times = (0..<30).map { _ -> Double in
                let start = DispatchTime.now().uptimeNanoseconds
                for opaque in isOpaque { _ = Painter.image(size: size, scale: scale, isDark: true, isOpaque: opaque) { draw(opaque, $0) } }
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            }.sorted()
            print(String(format: "TIMES %@ %.0fx: median %.1f, slowest %.1f", name, scale, times[15], times[29]))
        }
        let reading = Reading.board(isLoud: true), layout = FanLayout(full, reading.plot), fans = FanArt(layout: layout)
        let line = try XCTUnwrap(FanLine(reading, layout, isPaused: false)), marker = FanMarker(reading, layout, pointed: 75, isPaused: false)
        let stage = PictureStage.full(FanArt.destination, hasFans: false), none = FanlessArt(layout: FanlessLayout(stage, of: .of(.macBookAir, hasBattery: true)))
        let watts = PowerReading.board(), place = PowerLayout(power)
        func moved(_ rect: CGRect, _ painter: Painter) { painter.context.translateBy(x: -rect.minX, y: -rect.minY) }
        for scale in [1, 2] as [CGFloat] {
            time("fans, fixed", scale, full.size, isOpaque: [true]) { fans.drawBack($1) }
            time("fans, line", scale, layout.live.size) { moved(layout.live, $1); FanLine.draw(line, with: $1) }
            time("fans, marker", scale, layout.live.size) { moved(layout.live, $1); FanMarker.draw(marker, with: $1) }
            time("fan card, ring", scale, FanGauge.area.size) { FanGauge.draw(FanGauge(Reading.fan("Fan", 3000), isPaused: false), with: $1) }
            time("no fans, fixed", scale, stage.size, isOpaque: [true, false]) { $0 ? none.drawBack($1) : none.drawFront($1) }
            time("power, fixed", scale, power.size, isOpaque: [true]) { PowerArt(stage: power).drawBack($1) }
            time("power, layers", scale, place.plot.size) { moved(place.plot, $1); PowerLayers.draw(PowerLayers(watts, place, selected: nil, isPaused: false), with: $1) }
        }
    }
}
#endif
