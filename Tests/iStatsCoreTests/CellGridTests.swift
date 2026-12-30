import XCTest
@testable import iStatsCore

final class CellGridTests: XCTestCase {

    private func check(_ grid: CellGrid, x: Double, y: Double, width: Double, height: Double, _ name: String) {
        let cells = grid.cells
        guard let left = cells.map(\.x).min(), let right = cells.map(\.maxX).max(),
              let top = cells.map(\.y).min(), let bottom = cells.map(\.maxY).max() else { return }
        XCTAssertGreaterThanOrEqual(left, x - 1e-9, name)
        XCTAssertLessThanOrEqual(right, x + width + 1e-9, name)
        XCTAssertGreaterThanOrEqual(top, y - 1e-9, name)
        XCTAssertLessThanOrEqual(bottom, y + height + 1e-9, name)
        XCTAssertEqual(left - x, x + width - right, accuracy: 1e-9, name)
        XCTAssertEqual(top - y, y + height - bottom, accuracy: 1e-9, name)
    }

    func testCellsStayInsideWithEqualMargins() {
        for width in stride(from: 5.0, through: 400, by: 7.3) {
            for height in [6.0, 7.6, 10, 17.7, 96, 215.5] {
                let grid = CellGrid(x: 13, y: 7, width: width, height: height)
                check(grid, x: 13, y: 7, width: width, height: height, "\(width) x \(height)")
                // As many as fit: the space left over is smaller than one more cell and its gap.
                if grid.columns > 0 { XCTAssertLessThan((grid.originX - 13) * 2, 10) }
            }
        }
    }

    func testAFrameForWholeCellsKeepsThemAll() {
        let grid = CellGrid(width: 10 * 7.6 + 9 * 2.4, height: 7.6)
        XCTAssertEqual(grid.columns, 10)
        XCTAssertEqual(grid.rows, 1)
        XCTAssertEqual(grid.originX, 0, accuracy: 1e-9)
    }

    func testTooSmallOrImpossibleFramesAreEmpty() {
        for (width, height) in [(0.0, 50.0), (-3, 10), (.nan, 10), (5, 5), (.infinity, 10)] {
            XCTAssertTrue(CellGrid(width: width, height: height).cells.isEmpty)
        }
    }

    func testCoresStayInTheirPane() {
        let macs: [(Int, Int?, Int?)] = [
            (4, nil, nil), (8, nil, nil), (8, 4, 4), (10, 4, 6), (10, 2, 8), (12, 6, 6), (12, 4, 8), (14, 4, 10),
            (16, 4, 12), (20, 4, 16), (24, 8, 16), (28, nil, nil), (32, 8, 24), (64, 16, 48), (1, nil, nil),
        ]
        for (count, small, large) in macs {
            let name = "\(count) cores, \(small ?? 0) + \(large ?? 0)"
            let layout = CoreArrangement(coreCount: count, efficiencyCores: small, performanceCores: large)
            XCTAssertEqual(layout.coreCount, count, name)
            XCTAssertEqual(layout.clusters.count, small == nil ? 1 : 2, name)
            let cells = (0..<count).compactMap(layout.cell)
            XCTAssertEqual(cells.count, count, name)
            for (index, cell) in cells.enumerated() {
                XCTAssertGreaterThanOrEqual(cell.x, 14, name)
                XCTAssertLessThanOrEqual(cell.maxX, CoreArrangement.paneWidth - 10, name)
                XCTAssertGreaterThanOrEqual(cell.y, 42, name)
                XCTAssertLessThanOrEqual(cell.maxY, CoreArrangement.paneHeight - 10, name)
                XCTAssertEqual(cell.width, cell.width.rounded(), name)
                if layout.showsLabels {
                    XCTAssertGreaterThanOrEqual(cell.width, 60, "\(name): a name and a number must fit")
                    XCTAssertGreaterThanOrEqual(cell.height, 34, name)
                }
                for other in cells[(index + 1)...] {
                    XCTAssertFalse(cell.x < other.maxX && other.x < cell.maxX && cell.y < other.maxY && other.y < cell.maxY, "\(name): cells overlap")
                }
            }
        }
    }

    func testTheBoardsKeepTheirLayout() {
        let twelve = CoreArrangement(coreCount: 12, efficiencyCores: 6, performanceCores: 6)
        XCTAssertEqual(twelve.clusters.map(\.grid.columns), [2, 3])
        let first = twelve.cell(ofCore: 0), seventh = twelve.cell(ofCore: 6)
        XCTAssertEqual(first, CellGrid.Cell(x: 14, y: 42, width: 63, height: 49))
        XCTAssertEqual(seventh?.x ?? 0, 160, accuracy: 1)
        XCTAssertEqual(seventh?.width ?? 0, 67.2, accuracy: 0.5)
        XCTAssertEqual(seventh?.height, 77)
        XCTAssertEqual(twelve.cell(ofCore: 9)?.y, 124)

        let many = CoreArrangement(coreCount: 24, efficiencyCores: 8, performanceCores: 16)
        XCTAssertFalse(many.showsLabels)
        XCTAssertEqual(many.clusters.map(\.grid.columns), [2, 4])
        XCTAssertEqual(many.cell(ofCore: 0), CellGrid.Cell(x: 14, y: 42, width: 43, height: 38))
        XCTAssertEqual(many.cell(ofCore: 8)?.width ?? 0, 63.3, accuracy: 0.5)
    }

    func testTitlesAndCurvesHaveRoom() {
        for (small, large) in [(4, 4), (6, 4), (4, 6), (6, 5), (6, 6), (4, 8), (4, 10), (4, 12), (8, 24), (6, 12), (8, 16)] {
            let layout = CoreArrangement(coreCount: small + large, efficiencyCores: small, performanceCores: large)
            for cluster in layout.clusters {
                XCTAssertGreaterThanOrEqual(cluster.right - cluster.left, 86, "\(small)+\(large) \(cluster.group)")
            }
        }
        // This Mac: the cells have the size of those on the board.
        let layout = CoreArrangement(coreCount: 12, efficiencyCores: 4, performanceCores: 8)
        XCTAssertEqual(layout.clusters.map(\.grid.columns), [2, 3])
        XCTAssertEqual(layout.clusters.map(\.grid.rows), [2, 3])
    }

    func testNumbersThatDoNotAddUpGiveOneGroup() {
        XCTAssertEqual(CoreArrangement(coreCount: 12, efficiencyCores: 4, performanceCores: 4).clusters.map(\.group), [.all])
        XCTAssertTrue(CoreArrangement(coreCount: 0).clusters.isEmpty)
        XCTAssertNil(CoreArrangement(coreCount: 0).cell(ofCore: 0))
    }

    func testCurveEndsAtTheLastReading() {
        let readings = (0...60).map { (secondsAgo: Double($0), value: $0 == 0 ? 73.0 : 20.0) }
        let points = MinuteCurve.points(readings)
        XCTAssertEqual(points.count, MinuteCurve.pointCount)
        XCTAssertEqual(points.last, MinuteCurve.Point(x: 1, value: 73))
        XCTAssertEqual(points.first?.x, 0)
        XCTAssertTrue(points.allSatisfy { (19.999...73).contains($0.value) })
    }

    func testCurveLeavesTimeWithoutReadingsEmpty() throws {
        let points = MinuteCurve.points((0...15).map { (secondsAgo: Double($0), value: 40) })
        XCTAssertEqual(try XCTUnwrap(points.first).x, 0.75, accuracy: 0.05)
        XCTAssertTrue(MinuteCurve.points([]).isEmpty)
        XCTAssertTrue(MinuteCurve.points([(secondsAgo: 0, value: 5)]).isEmpty)
        XCTAssertTrue(MinuteCurve.points([(secondsAgo: 0, value: .nan), (secondsAgo: 5, value: .nan)]).isEmpty)
    }
}
