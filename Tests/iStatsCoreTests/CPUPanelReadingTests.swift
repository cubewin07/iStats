import XCTest
@testable import iStatsCore

final class CPUPanelReadingTests: XCTestCase {
    private func cpu(_ total: Double, user: Double, system: Double, cores: Int = 4) -> CPUSample {
        CPUSample(totalUsage: total, perCore: Array(repeating: total, count: cores), user: user, system: system, idle: 100 - total)
    }

    func testSharesAddUpToTheNumberAtTheTop() throws {
        let board = try XCTUnwrap(CPUShares(cpu(34, user: 24, system: 10)))
        XCTAssertEqual([board.apps, board.macOS, board.idle], [24, 10, 66])
        // Rounded one by one these would be 24 and 10, below a 35 at the top.
        let close = try XCTUnwrap(CPUShares(cpu(34.8, user: 24.4, system: 10.4)))
        XCTAssertEqual([close.apps, close.macOS, close.idle], [24, 11, 65])
        for tenth in 0...1000 {
            let total = Double(tenth) / 10
            let shares = try XCTUnwrap(CPUShares(cpu(total, user: total * 0.7, system: total * 0.3)))
            XCTAssertEqual(shares.apps + shares.macOS + shares.idle, 100)
            XCTAssertEqual(shares.apps + shares.macOS, Int(total.rounded()))
            XCTAssertGreaterThanOrEqual(min(shares.apps, shares.macOS, shares.idle), 0)
        }
        XCTAssertNil(CPUShares(cpu(.nan, user: 1, system: 1)))
    }

    func testTheWaitingLineInWords() {
        func words(_ load: Double, _ cores: Int = 12) -> String? { PanelSentences.waitingLine(load, cores: cores) }
        XCTAssertEqual(words(0.2), "Almost nothing to do. Nothing has to wait.")
        XCTAssertEqual(words(4.21), "Work for about 4 of 12 cores. Nothing has to wait.")
        XCTAssertEqual(words(0.7), "Work for about 1 of 12 cores. Nothing has to wait.")
        XCTAssertEqual(words(12.2), "Work for all 12 cores. There is no room left.")
        XCTAssertEqual(words(13), "More work than all 12 cores can do at once. About 1 task waits.")
        XCTAssertEqual(words(31.6), "More work than all 12 cores can do at once. About 20 tasks wait.")
        XCTAssertEqual(words(0.5, 1), "Work for about 1 of 1 core. Nothing has to wait.")
        for load in [Double.nan, .infinity, -1] { XCTAssertNil(words(load)) }
        XCTAssertNil(words(1, 0))
    }

    func testArrowKeysReachEveryCore() {
        for (small, large) in [(0, 4), (4, 4), (6, 6), (4, 10), (8, 16), (8, 24)] {
            let layout = CoreArrangement(coreCount: small + large, efficiencyCores: small, performanceCores: large)
            var reached: Set<Int> = [0], open = [0]
            while let core = open.popLast() {
                for direction in CoreArrangement.Direction.allCases {
                    guard let next = layout.neighbor(ofCore: core, toward: direction), reached.insert(next).inserted else { continue }
                    open.append(next)
                }
            }
            XCTAssertEqual(reached.count, small + large, "\(small) + \(large)")
        }
        // The board: E1 to E6 in two columns, P7 to P12 in three.
        let board = CoreArrangement(coreCount: 12, efficiencyCores: 6, performanceCores: 6)
        XCTAssertEqual(board.neighbor(ofCore: 0, toward: .right), 1)
        XCTAssertEqual(board.neighbor(ofCore: 0, toward: .down), 2)
        XCTAssertEqual(board.neighbor(ofCore: 1, toward: .right), 6, "Across the gap")
        XCTAssertEqual(board.neighbor(ofCore: 6, toward: .down), 9)
        XCTAssertNil(board.neighbor(ofCore: 0, toward: .left))
        XCTAssertNil(board.neighbor(ofCore: 11, toward: .right))
        XCTAssertNil(board.neighbor(ofCore: 40, toward: .right))
    }

    // MARK: - The total behind the apps

    private let start = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    func testAProcessorReadLessOftenStillCoversEveryAppReading() {
        let readings = [0, 5, 10].map { Sample(value: cpu(Double($0) + 10, user: 5, system: 5), timestamp: at(Double($0))) }
        let totals = AppStack.cpuTotals(readings, interval: 5, until: at(13).timeIntervalSince1970)
        XCTAssertEqual(totals.map { $0.timestamp - start.timeIntervalSince1970 }, Array(0...13).map(Double.init))
        // Each counts back to the one before it, and the last one goes on. 100 is one core, and there are 4.
        XCTAssertEqual(totals.map(\.value), [40, 60, 60, 60, 60, 60, 80, 80, 80, 80, 80, 80, 80, 80])
        // Nothing was measured during a break.
        let paused = [0, 1, 41, 42].map { Sample(value: cpu(10, user: 5, system: 5), timestamp: at($0)) }
        XCTAssertEqual(AppStack.cpuTotals(paused, interval: 1, until: at(42).timeIntervalSince1970).count, 4)
        XCTAssertTrue(AppStack.cpuTotals([], interval: 1, until: 0).isEmpty)
    }

    func testTheLineBeginsAtTheEdgeAndTheRankingIsThatOfTheMinute() throws {
        var history = AppHistory()
        for second in stride(from: 0.0, through: 100, by: 2) {
            // "old" was the busiest before the minute only.
            history.record([TestApps.app("a", cpu: second), TestApps.app("old", cpu: second < 38 ? 900 : 0)], at: at(second), seconds: 2)
        }
        var tones = AppTones()
        let end = at(100.5)
        let plain = try XCTUnwrap(AppStack.make(history: history, reading: .cpu, span: .minute, tones: &tones, at: end))
        XCTAssertGreaterThan(try XCTUnwrap(plain.moments.first).timestamp, at(40).timeIntervalSince1970)
        XCTAssertNil(plain.minuteBefore.map { $0.timestamp < at(40).timeIntervalSince1970 ? $0 : nil } ?? nil)

        let led = try XCTUnwrap(AppStack.make(history: history, reading: .cpu, span: .minute, leadIn: 30, tones: &tones, at: end))
        XCTAssertLessThanOrEqual(try XCTUnwrap(led.moments.first).timestamp, at(40).timeIntervalSince1970)
        XCTAssertEqual(led.layers.map(\.id), ["a"])
        XCTAssertEqual(led.minuteBefore?.values, [40])
        XCTAssertEqual(led.moments.last?.values, [100])
        // Only older readings are no chart of the last minute.
        XCTAssertNil(AppStack.make(history: history, reading: .cpu, span: .minute, leadIn: 30, tones: &tones, at: at(170)))
    }
}
