import XCTest
@testable import iStatsCore

final class FastestDownloadTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var fastest = FastestDownload()

    override func setUp() {
        super.setUp()
        fastest = FastestDownload()
    }

    private func read(_ total: UInt64, at seconds: TimeInterval, on name: String? = "en0", others: [InterfaceThroughput] = []) {
        let interfaces = name.map { [interface($0, total)] } ?? []
        fastest.record(NetworkSample(interfaces: interfaces + others, primaryInterface: name),
                       at: start.addingTimeInterval(seconds))
    }

    private func interface(_ name: String, _ total: UInt64) -> InterfaceThroughput {
        // An absurd rate, to show that only the totals are used.
        InterfaceThroughput(interfaceName: name, bytesInPerSec: 9e9, bytesOutPerSec: 0, totalBytesIn: total, totalBytesOut: 0)
    }

    func testKeepsTheHighestSpeed() {
        XCTAssertNil(fastest.bytesPerSecond)
        read(0, at: 0)
        XCTAssertNil(fastest.bytesPerSecond, "one reading is no speed")
        read(2_000_000, at: 2)
        XCTAssertEqual(fastest.bytesPerSecond, 1_000_000)
        read(12_000_000, at: 4)
        read(12_000_100, at: 6)
        XCTAssertEqual(fastest.bytesPerSecond, 5_000_000)
    }

    func testTheFirstReadingAfterSleepOnlySetsTheStart() {
        read(0, at: 0)
        read(100, at: 1)
        read(90_000_000_000, at: 3_600)
        XCTAssertEqual(fastest.bytesPerSecond, 100)
        read(90_000_001_000, at: 3_601)
        XCTAssertEqual(fastest.bytesPerSecond, 1_000)
    }

    func testReadingsOneMinuteApartStillCount() {
        read(0, at: 0)
        read(6_000, at: 60)
        XCTAssertEqual(fastest.bytesPerSecond, 100)
    }

    func testACounterThatWasResetOrJumpedIsLeftOut() {
        read(5_000_000_000, at: 0)
        read(1_000, at: 1)
        XCTAssertNil(fastest.bytesPerSecond)
        read(4_294_968_296, at: 2)
        XCTAssertNil(fastest.bytesPerSecond, "4 GB in a second is no download")
        read(4_294_969_296, at: 3)
        XCTAssertEqual(fastest.bytesPerSecond, 1_000)
    }

    func testAClockSetBackIsLeftOut() {
        read(0, at: 0)
        read(1_000_000, at: -100)
        XCTAssertNil(fastest.bytesPerSecond)
        read(1_000_500, at: -99)
        XCTAssertEqual(fastest.bytesPerSecond, 500)
    }

    func testTwoReadingsInQuickSuccessionAreJudgedTogether() {
        read(0, at: 0)
        read(1_000_000, at: 0.01)
        XCTAssertNil(fastest.bytesPerSecond)
        read(1_000_000, at: 1)
        XCTAssertEqual(fastest.bytesPerSecond, 1_000_000)
    }

    func testOnlyTheConnectionInUseCounts() {
        read(0, at: 0, others: [interface("utun4", 0), interface("bridge0", 0)])
        read(1_000, at: 1, others: [interface("utun4", 1_000), interface("bridge0", 900_000_000)])
        XCTAssertEqual(fastest.bytesPerSecond, 1_000)
    }

    func testChangingOrLosingTheConnectionStartsAgain() {
        read(0, at: 0)
        read(700_000_000, at: 1, on: "en7")
        read(0, at: 2, on: nil)
        read(800_000_000, at: 3, on: "en7")
        XCTAssertNil(fastest.bytesPerSecond)
        read(800_000_200, at: 4, on: "en7")
        XCTAssertEqual(fastest.bytesPerSecond, 200)
    }
}
