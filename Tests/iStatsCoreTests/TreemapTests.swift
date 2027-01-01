import XCTest
@testable import iStatsCore

final class TreemapTests: XCTestCase {

    private let rect = CGRect(x: 10, y: 20, width: 364, height: 142)

    private func items(_ values: [Double]) -> [Treemap.Item] {
        values.enumerated().map { Treemap.Item(id: String(format: "%03d", $0.offset), value: $0.element) }
    }

    private func assertCovers(_ blocks: [Treemap.Block], _ rect: CGRect, _ message: String, line: UInt = #line) {
        let area = blocks.reduce(0) { $0 + $1.frame.width * $1.frame.height }
        XCTAssertEqual(area, rect.width * rect.height, accuracy: 1e-6 * rect.width * rect.height, message, line: line)
        for (index, block) in blocks.enumerated() {
            XCTAssertTrue(rect.insetBy(dx: -1e-6, dy: -1e-6).contains(block.frame), message, line: line)
            for other in blocks.dropFirst(index + 1) {
                let shared = block.frame.intersection(other.frame)
                XCTAssertTrue(shared.isNull || shared.width < 1e-6 || shared.height < 1e-6, message, line: line)
            }
        }
    }

    func testBlocksCoverTheAreaAndNeverOverlap() {
        var seed: UInt64 = 42
        func random() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 40) / Double(1 << 24)
        }
        for count in [1, 2, 3, 5, 8, 13, 40, 176] {
            for size in [rect, CGRect(x: 0, y: 0, width: 142, height: 364), CGRect(x: 0, y: 0, width: 90, height: 31)] {
                let values = (0..<count).map { _ in pow(random(), 4) * 6e9 + 1 }
                let other = random() * 3e9
                let blocks = Treemap.blocks(items: items(values), other: other, in: size)
                assertCovers(blocks, size, "\(count) apps in \(size)")
                XCTAssertEqual(blocks.reduce(0) { $0 + $1.value }, values.reduce(other, +), accuracy: 10)
                XCTAssertLessThanOrEqual(blocks.filter { $0.id == nil }.count, 1)
                if blocks.count > 1 {
                    XCTAssertTrue(blocks.allSatisfy {
                        $0.frame.width >= Treemap.smallestSize.width - 1e-6 && $0.frame.height >= Treemap.smallestSize.height - 1e-6
                    })
                }
            }
        }
    }

    func testAreasFollowTheValues() {
        let blocks = Treemap.blocks(items: items([3, 6, 0.1]), other: 2.9, in: rect)
        XCTAssertEqual(blocks.map(\.id), ["001", "000", nil], "The smallest joins everything else")
        XCTAssertEqual(blocks.map(\.value), [6, 3, 3])
        for block in blocks where block.isToScale {
            XCTAssertEqual(block.frame.width * block.frame.height / (rect.width * rect.height), block.value / 12, accuracy: 1e-9)
        }
        XCTAssertTrue(blocks.allSatisfy(\.isToScale))
    }

    func testALargeRestLeavesRoomForThreeNames() {
        // A full Mac with much that iStats may not read, and one with many small apps. Before, one or no app had a name.
        let area = CGRect(x: 0, y: 0, width: 372, height: 146), smallest = CGSize(width: 92, height: 40)
        for (values, other) in [([6.2, 3.1, 2.4, 1.3, 0.9], 12.1), (Array(repeating: 1.0, count: 40), 0), ([1.4, 1.2, 0.8, 0.7, 0.6], 10)] {
            let blocks = Treemap.blocks(items: items(values), other: other, in: area, smallest: smallest)
            XCTAssertEqual(blocks.map(\.id), ["000", "001", "002", nil], "\(values)")
            assertCovers(blocks, area, "\(values)")
            for block in blocks {
                XCTAssertGreaterThanOrEqual(block.frame.width, smallest.width - 1e-9)
                XCTAssertGreaterThanOrEqual(block.frame.height, smallest.height - 1e-9)
            }
            XCTAssertGreaterThanOrEqual(blocks[0].frame.height, blocks[1].frame.height)
            XCTAssertGreaterThanOrEqual(blocks[1].frame.height, blocks[2].frame.height)
        }
    }

    func testATinyRestDoesNotHideTheOneBigApp() {
        let blocks = Treemap.blocks(items: items([1_000, 1, 1]), in: rect)
        XCTAssertEqual(blocks.map(\.id), ["000", nil])
        XCTAssertEqual(blocks[1].frame.width, Treemap.smallestSize.width)
        XCTAssertFalse(blocks[1].isToScale)
        assertCovers(blocks, rect, "Sliver")
    }

    func testManySmallAppsBecomeOneBlock() {
        let blocks = Treemap.blocks(items: items(Array(repeating: 1, count: 500)), in: CGRect(x: 0, y: 0, width: 80, height: 40))
        XCTAssertEqual(blocks.map(\.id), [nil])
        XCTAssertEqual(blocks[0].value, 500)
    }

    func testImpossibleInput() {
        XCTAssertEqual(Treemap.blocks(items: [], in: rect), [])
        XCTAssertEqual(Treemap.blocks(items: items([0, -1, .nan, .infinity]), other: .nan, in: rect), [])
        XCTAssertEqual(Treemap.blocks(items: items([1]), in: .zero), [])
        XCTAssertEqual(Treemap.blocks(items: items([1]), in: .null), [])
        XCTAssertEqual(Treemap.blocks(items: [], other: 5, in: rect).map(\.id), [nil])
        XCTAssertEqual(Treemap.blocks(items: items([5]), in: rect).map(\.frame), [rect])
    }

    func testEqualValuesKeepTheirOrder() {
        let first = Treemap.blocks(items: items([2, 2, 2]), in: rect)
        XCTAssertEqual(first, Treemap.blocks(items: items([2, 2, 2]).reversed(), in: rect))
    }

    /// The apps of the board `A-Memory`. Safari alone made a column a little too thin to read, and then only Xcode was left.
    func testAThinColumnTakesTheNextApp() {
        let area = CGRect(x: 0, y: 0, width: 372, height: 146)
        let blocks = Treemap.blocks(items: items([6.2, 3.1, 2.4, 1.3]), other: 2.8, in: area, smallest: CGSize(width: 92, height: 40))
        XCTAssertEqual(blocks.map(\.id), ["000", "001", "002", "003", nil])
        XCTAssertEqual(blocks[1].frame.minX, blocks[2].frame.minX)
        assertCovers(blocks, area, "Board")
    }
}
