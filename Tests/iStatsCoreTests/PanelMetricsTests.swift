import XCTest
@testable import iStatsCore

final class PanelMetricsTests: XCTestCase {

    func testBothInterfaces() {
        let old = PanelMetrics.current(isCutaway: false)
        XCTAssertEqual([old.width, old.minimumHeight, old.maximumHeight, old.cornerRadius], [352, 160, 640, 16])
        let new = PanelMetrics.current(isCutaway: true)
        XCTAssertEqual([new.width, new.maximumHeight, new.cornerRadius], [420, 788, 18])
        XCTAssertLessThanOrEqual(new.minimumHeight, 560)
    }

    func testHeightStaysInRange() {
        XCTAssertEqual(PanelMetrics.cutaway.height(for: 1_300), 788)
        XCTAssertEqual(PanelMetrics.cutaway.height(for: 700.6), 700)
        XCTAssertEqual(PanelMetrics.cutaway.height(for: 100), StageLayout.minimumHeight)
        XCTAssertEqual(PanelMetrics.instrument.height(for: 400), 400)
        XCTAssertEqual(PanelMetrics.instrument.height(for: 0), 160)
    }

    func testOnlyTheLargePanelFollowsTheScreen() {
        let low = CGRect(x: 0, y: 70, width: 1280, height: 700)
        XCTAssertEqual(PanelMetrics.cutaway.height(for: 788, on: low), 686)
        XCTAssertEqual(PanelMetrics.cutaway.height(for: 788, on: CGRect(x: 0, y: 0, width: 2560, height: 1400)), 788)
        XCTAssertEqual(PanelMetrics.cutaway.height(for: 788, on: CGRect(x: 0, y: 0, width: 800, height: 300)), StageLayout.minimumHeight)
        XCTAssertEqual(PanelMetrics.instrument.height(for: 900, on: CGRect(x: 0, y: 0, width: 1280, height: 500)), 640)
        XCTAssertEqual(PanelMetrics.instrument.height(for: 400.4), 400.4, "Never rounded in the old interface")
        XCTAssertTrue(PanelMetrics.cutaway.isSolid)
        XCTAssertFalse(PanelMetrics.instrument.isSolid)
    }

    func testImpossibleHeights() {
        XCTAssertEqual(PanelMetrics.cutaway.height(for: .nan), 788)
        XCTAssertEqual(PanelMetrics.cutaway.height(for: .infinity), 788)
        XCTAssertEqual(PanelMetrics.cutaway.height(for: -.infinity), StageLayout.minimumHeight)
    }
}
