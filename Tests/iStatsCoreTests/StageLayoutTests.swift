import XCTest
@testable import iStatsCore

final class StageLayoutTests: XCTestCase {

    private let destinations = PanelDestination.strip(categories: MetricCategory.allCases)
    private let cpu = PanelDestination.category(.cpu)
    private let thermal = PanelDestination.category(.thermal)

    private func fit(
        _ destination: PanelDestination, _ height: CGFloat, tab: PopoverTab = .overview, strip: Bool = false
    ) throws -> StageLayout {
        try XCTUnwrap(StageLayout(for: destination, tab: tab, availableHeight: height, hasStrip: strip))
    }

    func testTheNormalHeightMatchesTheBoards() throws {
        for destination in destinations {
            let layout = try fit(destination, 788)
            XCTAssertEqual(layout.picture, StageLayout.Picture.of(destination).full)
            XCTAssertEqual(layout.pictureScale, 1)
            XCTAssertEqual(layout.height, 788)
        }
        XCTAssertEqual(try fit(cpu, 788).cards, 296)
        XCTAssertEqual(try fit(.overview, 788).cards, 276, "Overview has no tabs")
    }

    func testThePictureShrinksBeforeTheCards() throws {
        let layout = try fit(cpu, 700)
        XCTAssertEqual(layout.picture, 296)
        XCTAssertEqual(layout.cards, 296, "As much as at 788")
        for destination in destinations {
            let normal = try fit(destination, 788)
            for height in stride(from: CGFloat(787), through: 560, by: -1) {
                let layout = try fit(destination, height)
                if layout.cards < normal.cards {
                    XCTAssertEqual(layout.picture, StageLayout.Picture.of(destination).small, "\(destination) at \(height)")
                }
            }
        }
    }

    func testEveryPictureIsStillThereAt560EvenWithAnAlert() throws {
        for destination in destinations {
            for strip in [false, true] {
                let layout = try fit(destination, 560, strip: strip)
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(layout.pictureScale), 0.49, "\(destination)")
                XCTAssertGreaterThanOrEqual(layout.cards, StageLayout.minimumCards)
            }
        }
    }

    func testCardsKeepTheirMinimumAndThePanelFits() throws {
        for destination in destinations {
            for tab in PopoverTab.allCases {
                for strip in [false, true] {
                    for height in stride(from: CGFloat(1), through: 900, by: 7) {
                        let layout = try fit(destination, height, tab: tab, strip: strip)
                        XCTAssertGreaterThanOrEqual(layout.cards, StageLayout.minimumCards)
                        if height >= StageLayout.minimumHeight {
                            XCTAssertEqual(layout.height, min(788, height), "\(destination) \(tab) at \(height)")
                        }
                    }
                }
            }
        }
    }

    func testAVeryLowPanelKeepsOnlyTheHeadline() throws {
        let layout = try fit(cpu, StageLayout.minimumHeight)
        XCTAssertEqual(layout.picture, 116)
        XCTAssertNil(layout.pictureScale)
    }

    func testOtherTabsKeepOnlyTheHeadline() throws {
        for destination in destinations where destination != .overview && destination != thermal {
            for tab in PopoverTab.allCases where tab != .overview {
                let layout = try fit(destination, 788, tab: tab)
                XCTAssertEqual(layout.picture, StageLayout.Picture.of(destination).headline)
                XCTAssertNil(layout.pictureScale)
            }
        }
    }

    func testTemperatureKeepsItsMapOnSensors() throws {
        XCTAssertEqual(try fit(thermal, 788, tab: .detail), try fit(thermal, 788))
        XCTAssertEqual(try fit(thermal, 788, tab: .history).picture, 154)
    }

    /// As on `A-CPU-Paused`. The picture is not drawn again when a strip comes or goes.
    func testAStripTakesItsSpaceFromTheCards() throws {
        let layout = try fit(cpu, 788, strip: true)
        XCTAssertEqual(layout.picture, 384)
        XCTAssertEqual(layout.cards, 246)
        for destination in destinations {
            for height in stride(from: CGFloat(788), through: 560, by: -4) {
                XCTAssertEqual(try fit(destination, height).picture, try fit(destination, height, strip: true).picture)
            }
        }
    }

    /// Its charge would cover the chart on anything lower. A Mac without a battery has another picture there.
    func testTheBatteryStaysReadableOnALowScreen() throws {
        let power = PanelDestination.category(.power)
        XCTAssertEqual(StageLayout.Picture.of(power).smallScale, 0.6)
        XCTAssertEqual(StageLayout.Picture.of(power, hasBattery: false).smallScale, StageLayout.smallScale)
        for height in stride(from: CGFloat(788), through: 400, by: -1) {
            guard let scale = try fit(power, height).pictureScale else { continue }
            XCTAssertGreaterThanOrEqual(scale, 0.598, "at \(height)") // the picture has a whole height
        }
    }

    func testOtherMacs() throws {
        let fanless = try XCTUnwrap(StageLayout(for: .category(.fan), tab: .history, availableHeight: 788, hasFans: false))
        XCTAssertEqual(fanless.picture, 424)
        XCTAssertEqual(fanless.cards, 298, "One page, so no tabs")
        let desktop = try XCTUnwrap(StageLayout(for: .category(.power), availableHeight: 788, hasBattery: false))
        XCTAssertEqual(desktop.picture, 372)
    }

    func testImpossibleHeights() {
        for height in [0, -20, CGFloat.nan, .infinity] {
            XCTAssertNil(StageLayout(for: cpu, availableHeight: height))
        }
    }
}
