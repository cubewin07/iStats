import XCTest
@testable import iStatsCore

final class MemoryCellsTests: XCTestCase {

    private let gigabyte = 1_073_741_824.0

    /// In gigabytes. Free is what is left unless it is given.
    private func sample(
        _ total: Double, apps: Double?, wired: Double, compressed: Double, cached: Double, free: Double? = nil
    ) -> MemorySample {
        func bytes(_ value: Double) -> UInt64 { UInt64(max(0, value) * gigabyte) }
        let used = (apps ?? 0) + wired + compressed
        return MemorySample(
            total: bytes(total), used: bytes(used), free: bytes(free ?? total - used - cached), wired: bytes(wired),
            compressed: bytes(compressed), cached: bytes(cached), swapUsed: 0, pressure: .normal,
            appMemory: apps.map(bytes)
        )
    }

    private func counts(_ sample: MemorySample) throws -> [Int] {
        try XCTUnwrap(MemoryCells(sample)).parts.map(\.cells)
    }

    func testTheBoard() throws {
        // The board draws 63, 16, 15, 32 and 18 for the same amounts.
        XCTAssertEqual(try counts(sample(36, apps: 15.8, wired: 3.9, compressed: 3.7, cached: 8.1)), [63, 16, 15, 32, 18])
    }

    func testEverySizeAddsUpAndNothingPresentDisappears() throws {
        for total in [8.0, 16, 18, 24, 32, 36, 48, 64, 96, 128, 192, 256, 512] {
            for tiny in [0.000_001, 0.01, 0.3] {
                for wired in stride(from: 0.02, through: total * 0.5, by: total / 23) {
                    let sample = sample(total, apps: total * 0.31, wired: wired, compressed: tiny, cached: total * 0.1)
                    let cells = try XCTUnwrap(MemoryCells(sample))
                    XCTAssertEqual(cells.cells.count, 144)
                    XCTAssertTrue(cells.parts.allSatisfy { ($0.cells > 0) == ($0.bytes > 0) }, "\(total) GB, \(tiny)")
                }
            }
        }
    }

    func testAlmostNothingOfFourKinds() throws {
        let bytes = MemorySample(
            total: 512 * 1_073_741_824, used: 3, free: 1, wired: 1, compressed: 1, cached: 512 * 1_073_741_824,
            swapUsed: 0, pressure: .normal, appMemory: 1
        )
        XCTAssertEqual(try counts(bytes), [1, 1, 1, 140, 1])
    }

    func testAKindThatIsNotThereHasNoCell() throws {
        let cells = try XCTUnwrap(MemoryCells(sample(16, apps: 6, wired: 2, compressed: 0, cached: 3)))
        XCTAssertEqual(cells[.compressed]?.cells, 0)
        XCTAssertFalse(cells.cells.contains(.compressed))
    }

    func testPackages() throws {
        let cells = try XCTUnwrap(MemoryCells(sample(36, apps: 15.8, wired: 3.9, compressed: 3.7, cached: 8.1)))
        XCTAssertEqual((0..<4).flatMap(cells.package), cells.cells)
        XCTAssertEqual(cells.package(0), Array(repeating: .apps, count: 36))
        XCTAssertEqual(cells.package(3).last, .free)
        XCTAssertEqual(cells.package(4), [])
        XCTAssertEqual(cells.package(-1), [])
    }

    func testMemoryThatNoKindCountsLooksFree() throws {
        let cells = try XCTUnwrap(MemoryCells(sample(16, apps: 4, wired: 2, compressed: 1, cached: 4, free: 1)))
        XCTAssertEqual(cells[.free]?.cells, 45, "1 GB free and 4 GB not counted")
        XCTAssertEqual(cells[.free]?.bytes, 1_073_741_824)
    }

    func testKindsThatAddUpToMoreThanThereIs() throws {
        XCTAssertEqual(try counts(sample(16, apps: 10, wired: 5, compressed: 5, cached: 10, free: 10)), [36, 18, 18, 36, 36])
    }

    func testAppsFromTheRestOfWhatIsUsed() throws {
        let reading = MemorySample(
            total: 100, used: 60, free: 20, wired: 10, compressed: 10, cached: 20, swapUsed: 0, pressure: .normal
        )
        XCTAssertEqual(MemoryCells(reading)?[.apps]?.bytes, 40)
    }

    func testMissingAndImpossibleInput() {
        XCTAssertNil(MemoryCells(sample(0, apps: 1, wired: 1, compressed: 1, cached: 1)))
        let contradiction = MemorySample(
            total: 100, used: 5, free: 20, wired: 10, compressed: 10, cached: 20, swapUsed: 0, pressure: .normal
        )
        XCTAssertNil(MemoryCells(contradiction), "Less used than wired, and no reading for apps")
        let huge = MemorySample(
            total: .max, used: .max, free: .max, wired: .max, compressed: .max, cached: .max, swapUsed: 0,
            pressure: .normal, appMemory: .max
        )
        XCTAssertEqual(MemoryCells(huge)?.cells.count, 144)
    }
}
