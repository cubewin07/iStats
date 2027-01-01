import CoreGraphics
import XCTest
@testable import iStatsCore

final class MachineLayoutTests: XCTestCase {
    private let layouts = [MachineLayout.macBookPro, .macBookAir, .iMac, .macMini, .macStudio]
    private let maps: [(String, MachineMap)] = [
        ("Overview MacBook Pro", .overviewMacBookPro), ("Overview MacBook Air", .overviewMacBookAir),
        ("Overview Mac mini", .overviewMacMini), ("Overview Mac Studio", .overviewMacStudio),
        ("Settings MacBook Pro", .settingsMacBookPro), ("Settings Mac mini", .settingsMacMini),
        ("Settings Mac Studio", .settingsMacStudio), ("Overview iMac", .overviewIMac),
        ("Settings MacBook Air", .settingsMacBookAir), ("Settings iMac", .settingsIMac)
    ]

    private struct Item {
        let name: String
        let pane: DrawingPane
    }

    /// Everything solid, without the boards that carry other parts.
    private func items(_ layout: MachineLayout) -> [Item] {
        func named(_ name: String, _ panes: [DrawingPane]) -> [Item] { panes.map { Item(name: name, pane: $0) } }
        return layout.parts.map { Item(name: $0.source.rawValue, pane: $0.pane) }
            + named("memory package", layout.memoryPackages)
            + named("fan", layout.fans.map(pane))
            + named("speaker", layout.speakers.map { pane($0, radius: 0) } + layout.speakerChambers)
            + named("battery cell", layout.batteryCells)
            + named("trackpad", layout.trackpad.map { [$0] } ?? [])
            + named("power supply", layout.powerSupply.map { [$0] } ?? [])
            + named("camera", layout.camera.map { [pane($0)] } ?? [])
    }

    private func items(_ map: MachineMap) -> [Item] {
        map.parts.map { Item(name: $0.category.rawValue, pane: $0.pane) }
            + map.fans.map { Item(name: "fan", pane: pane($0)) }
            + map.speakers.map { Item(name: "speaker", pane: pane($0, radius: 0)) }
    }

    private func pane(_ fan: DrawingFan) -> DrawingPane { pane(fan.frame, radius: fan.radius) }

    private func pane(_ frame: CGRect, radius: Double) -> DrawingPane {
        DrawingPane(frame.minX, frame.minY, frame.width, frame.height, radius)
    }

    /// Distance from a point to the pane's straight-edged core, minus its corner radius. Negative is inside.
    private func distance(_ point: CGPoint, _ pane: DrawingPane) -> Double {
        let core = pane.frame.insetBy(dx: pane.radius, dy: pane.radius)
        let dx = max(core.minX - point.x, point.x - core.maxX), dy = max(core.minY - point.y, point.y - core.maxY)
        return hypot(max(0, dx), max(0, dy)) + min(0, max(dx, dy)) - pane.radius
    }

    /// Points along the edge of a pane, following its round corners.
    private func edge(_ pane: DrawingPane) -> [CGPoint] {
        let core = pane.frame.insetBy(dx: pane.radius, dy: pane.radius)
        let corners = [(core.maxX, core.maxY), (core.minX, core.maxY), (core.minX, core.minY), (core.maxX, core.minY)]
        let arcs = corners.enumerated().flatMap { quarter, corner in
            (0...12).map { step -> CGPoint in
                let angle = (Double(quarter) + Double(step) / 12) * .pi / 2
                return CGPoint(x: corner.0 + pane.radius * cos(angle), y: corner.1 + pane.radius * sin(angle))
            }
        }
        return arcs.enumerated().flatMap { index, from -> [CGPoint] in
            let to = arcs[(index + 1) % arcs.count]
            return (0..<20).map {
                let share = Double($0) / 20
                return CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
            }
        }
    }

    private func isInside(_ inner: DrawingPane, _ outer: DrawingPane) -> Bool {
        edge(inner).allSatisfy { distance($0, outer) <= 0.11 }
    }

    private func overlap(_ a: DrawingPane, _ b: DrawingPane) -> Bool {
        edge(a).contains { distance($0, b) < -0.11 } || edge(b).contains { distance($0, a) < -0.11 }
    }

    private func overlaps(_ items: [Item]) -> Set<String> {
        var found: Set<String> = []
        for (index, first) in items.enumerated() {
            for second in items[(index + 1)...] where overlap(first.pane, second.pane) {
                found.insert([first.name, second.name].sorted().joined(separator: " + "))
            }
        }
        return found
    }

    // MARK: - Temperature

    func testPartsStayInsideTheOutline() {
        for layout in layouts {
            for item in items(layout) + layout.boards.map({ Item(name: "board", pane: $0) }) {
                XCTAssertTrue(isInside(item.pane, layout.outline), "\(layout.family): \(item.name) \(item.pane.frame)")
            }
            for label in layout.labels {
                XCTAssertLessThan(distance(label.center, layout.outline), 0, "\(layout.family): \(label.text)")
            }
        }
    }

    /// The approved drawings overlap only here, on purpose.
    func testPartsDoNotOverlap() {
        let intended: [MachineFamily: Set<String>] = [
            // The battery's name covers its cells, and the trackpad lies on them.
            .macBookPro: ["battery + battery cell", "battery + trackpad", "battery cell + trackpad"],
            // The name covers the two upper cells. The trackpad lies between the lower ones.
            .macBookAir: ["battery + battery cell"],
            .iMac: [],
            // The fan lies in its own layer over the power supply.
            .macMini: ["fan + power supply"],
            .macStudio: []
        ]
        for layout in layouts {
            XCTAssertEqual(overlaps(items(layout)), intended[layout.family], "\(layout.family)")
        }
    }

    func testBoardsCarryWholePartsOnly() {
        for layout in layouts {
            for board in layout.boards {
                for item in items(layout) where overlap(item.pane, board) {
                    XCTAssertTrue(isInside(item.pane, board), "\(layout.family): \(item.name) hangs over a board")
                }
            }
        }
    }

    func testPortsLieOnTheEdge() {
        for layout in layouts {
            for port in layout.ports {
                let bounds = CGRect(origin: .zero, size: layout.size)
                XCTAssertTrue(port.intersects(bounds), "\(layout.family) \(port)")
                XCTAssertFalse(bounds.contains(port), "\(layout.family) \(port)")
            }
            for (index, port) in layout.ports.enumerated() {
                XCTAssertFalse(layout.ports[(index + 1)...].contains { $0.intersects(port) }, "\(layout.family) \(port)")
            }
        }
    }

    func testThePictureFitsThePanelAndIsCentred() {
        for layout in layouts {
            XCTAssertEqual(layout.origin.x * 2 + layout.size.width, 420, "\(layout.family)")
            XCTAssertEqual(layout.origin.y, 46)
        }
    }

    func testEveryMacHasWhatItReallyHas() {
        XCTAssertEqual(layouts.map(\.fans.count), [2, 0, 2, 1, 2])
        XCTAssertEqual(layouts.map(\.batteryCells.count), [6, 4, 0, 0, 0])
        XCTAssertEqual(layouts.map { $0.part(.battery) != nil }, [true, true, false, false, false])
        for layout in layouts {
            XCTAssertEqual(Set(layout.parts.map(\.source)).subtracting([.battery]), [.cpu, .gpu, .memory, .ssd])
            XCTAssertNil(layout.part(.peak))
        }
    }

    func testEveryFamilyIsDrawn() {
        for family in MachineFamily.allCases {
            for hasBattery in [true, false] {
                XCTAssertEqual(
                    MachineLayout.of(family, hasBattery: hasBattery).family, family.drawn(hasBattery: hasBattery)
                )
            }
        }
        XCTAssertEqual(MachineLayout.of(.macPro, hasBattery: false), .macStudio)
        XCTAssertEqual(MachineLayout.of(.unknown, hasBattery: true), .macBookPro)
        XCTAssertEqual(MachineLayout.of(.unknown, hasBattery: false), .macMini)
    }

    // MARK: - Fans

    func testMoreFansThanThePictureShowsTheTwoFastest() {
        let fans = [900, 1400, 1100, 1300].enumerated().map { FanReading(name: "Fan \($0.offset + 1)", rpm: $0.element) }
        XCTAssertEqual(MachineLayout.of(.macPro, hasBattery: false).drawnFans(fans).map(\.name), ["Fan 2", "Fan 4"])
        XCTAssertEqual(MachineLayout.macMini.drawnFans(fans).map(\.name), ["Fan 2"])
        XCTAssertEqual(MachineLayout.macBookAir.drawnFans(fans), [])
    }

    func testFewerOrEquallyFastFansKeepTheirOrder() {
        let fans = (1...3).map { FanReading(name: "Fan \($0)", rpm: 1000) }
        XCTAssertEqual(MachineLayout.macStudio.drawnFans(fans).map(\.name), ["Fan 1", "Fan 2"])
        XCTAssertEqual(MachineLayout.macStudio.drawnFans(Array(fans.prefix(2))).map(\.name), ["Fan 1", "Fan 2"])
        XCTAssertEqual(MachineLayout.macStudio.drawnFans([fans[2]]).map(\.name), ["Fan 3"])
        XCTAssertEqual(MachineLayout.macStudio.drawnFans([]), [])
    }

    // MARK: - Overview and the Settings map

    func testMapPartsStayInsideTheOutlineAndDoNotOverlap() {
        for (name, map) in maps {
            for item in items(map) {
                XCTAssertTrue(isInside(item.pane, map.outline), "\(name): \(item.name) \(item.pane.frame)")
            }
            XCTAssertEqual(overlaps(items(map)), [], name)
            XCTAssertTrue(CGRect(origin: .zero, size: map.size).contains(map.outline.frame), name)
        }
    }

    func testMapsHaveEveryCategoryOnce() {
        for (name, map) in maps {
            XCTAssertEqual(
                map.parts.map(\.category.rawValue).sorted(),
                MetricCategory.allCases.filter { $0 != .fan }.map(\.rawValue).sorted(), name
            )
            XCTAssertNil(map.part(.fan), name)
        }
    }

    func testMapsShowAsManyFansAsTheTemperaturePicture() {
        for family in MachineFamily.allCases {
            for hasBattery in [true, false] {
                let fans = MachineLayout.of(family, hasBattery: hasBattery).fans.count
                for map in [
                    MachineMap.overview(family, hasBattery: hasBattery), .settings(family, hasBattery: hasBattery)
                ] {
                    XCTAssertEqual(map.fans.count, fans, "\(family)")
                }
            }
        }
    }

    func testTheHeatPipeEndsInTheMiddleWithoutTheSecondFan() throws {
        for map in [MachineMap.overviewMacBookPro, .settingsMacBookPro, .overviewMacStudio, .settingsMacStudio, .overviewIMac, .settingsIMac] {
            let all = CGRect(origin: .zero, size: map.size)
            XCTAssertEqual(map.heatPipeArea(fanCount: nil), all)
            XCTAssertEqual(map.heatPipeArea(fanCount: 2), all)
            XCTAssertNil(map.heatPipeArea(fanCount: 0))
            let half = try XCTUnwrap(map.heatPipeArea(fanCount: 1))
            XCTAssertLessThan(half.maxX, map.fans[1].frame.minX)
            XCTAssertGreaterThan(half.maxX, map.fans[0].frame.maxX)
            let gpu = try XCTUnwrap(map.part(.gpu)).pane.frame
            XCTAssertTrue(gpu.minX < half.maxX && half.maxX < gpu.maxX, "The end is not hidden: \(half) \(gpu)")
        }
    }

    func testEveryFamilyHasItsOwnMaps() {
        for (family, overview, settings) in [
            (MachineFamily.macBookPro, MachineMap.overviewMacBookPro, MachineMap.settingsMacBookPro),
            (.macBookAir, .overviewMacBookAir, .settingsMacBookAir), (.iMac, .overviewIMac, .settingsIMac),
            (.macMini, .overviewMacMini, .settingsMacMini), (.macStudio, .overviewMacStudio, .settingsMacStudio)
        ] {
            let hasBattery = family == .macBookPro || family == .macBookAir
            XCTAssertEqual(MachineMap.overview(family, hasBattery: hasBattery), overview, "\(family)")
            XCTAssertEqual(MachineMap.settings(family, hasBattery: hasBattery), settings, "\(family)")
        }
        XCTAssertEqual(MachineMap.overview(.macPro, hasBattery: false), .overviewMacStudio)
        XCTAssertEqual(MachineMap.settings(.unknown, hasBattery: true), .settingsMacBookPro)
    }

    func testOnlyTheIMacHasAStandAndACamera() throws {
        for (name, map) in maps {
            XCTAssertEqual(map.stand != nil, name.hasSuffix("iMac"), name)
            XCTAssertEqual(map.camera != nil, name.hasSuffix("iMac"), name)
            if let camera = map.camera { XCTAssertTrue(map.outline.frame.contains(camera), name) }
        }
    }
}
