import XCTest
@testable import iStatsCore

final class OverviewAppsTests: XCTestCase {
    private func app(_ name: String, cpu: Double = 0, memory: Double = 0, gpu: Double = 0, disk: Double = 0, watts: Double = 0) -> AppUsage {
        AppUsage(
            id: name, name: name, bundleID: name, appPath: nil, mainPID: 1, startDate: nil, owner: .user,
            parts: [.init(
                pid: 1, name: name, cpuPercent: cpu, memoryBytes: UInt64(memory * 1_073_741_824), diskReadBytesPerSec: disk * 1e6, energyWatts: watts,
                gpuPercent: gpu)])
    }

    /// The apps of the boards.
    private var board: [AppUsage] {
        [
            app("Xcode", cpu: 182, memory: 6.2, disk: 61, watts: 4.1), app("WindowServer", cpu: 46, memory: 0.6, gpu: 7, watts: 0.9),
            app("Safari", cpu: 38, memory: 3.1, gpu: 3, disk: 1.6, watts: 0.8), app("Slack", cpu: 4, memory: 1.1, watts: 0.08),
            app("Notes", cpu: 0.02, memory: 0.1), app("Figma", cpu: 12, memory: 1.8, gpu: 12, disk: 0.4, watts: 0.4),
        ]
    }

    func testTheHighestCombinedShareComesFirst() {
        var table = OverviewApps()
        table.show(board)
        XCTAssertEqual(table.rows.count, OverviewApps.count)
        XCTAssertEqual(table.rows.first?.app.name, "Xcode")
        XCTAssertFalse(table.rows.contains { $0.app.name == "Notes" })

        // Small in every column, but in all of them, against one that leads a single column by little.
        table.show([app("One", cpu: 60), app("All", cpu: 40, memory: 1, gpu: 5, disk: 1, watts: 1)])
        XCTAssertEqual(table.rows.map(\.app.name), ["All", "One"])
        table.show([app("B"), app("A")])
        XCTAssertTrue(table.rows.isEmpty, "Nothing is in use")
    }

    func testCellsAreRealNumbersAndEmptyWithoutUse() {
        var table = OverviewApps()
        table.show(board)
        let cells = Dictionary(uniqueKeysWithValues: table.rows.map { ($0.app.name, table.cells(of: $0)) })
        XCTAssertEqual(cells["Xcode"]?.map(\.text), ["182%", "6.2 GB", "", "61 MB", "4.1 W"])
        XCTAssertEqual(cells["Xcode"]?.map(\.share), [1, 1, nil, 1, 1])
        XCTAssertEqual(cells["Safari"]?.map(\.text), ["38%", "3.1 GB", "3%", "1.6 MB", "0.80 W"])
        XCTAssertEqual(cells["Safari"]?[1].share ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(cells["Figma"]?[2].share, 1)
        XCTAssertEqual(OverviewApps.text(0.02, of: .cpu, standard: .si), "", "Less than can be written is no use")
        XCTAssertEqual(OverviewApps.text(.nan, of: .cpu, standard: .si), "")
    }

    func testAMissingColumnIsNeverZero() throws {
        var table = OverviewApps()
        table.show(board)
        for row in table.rows { XCTAssertEqual(table.cells(of: row, missing: [.graphics])[2], .init(text: "—", share: nil)) }
    }

    func testNoRowMovesUnderThePointer() {
        var table = OverviewApps()
        table.show([app("A", cpu: 10), app("B", cpu: 5)])
        table.hold(true)
        table.show([app("B", cpu: 90), app("C", cpu: 200)])
        XCTAssertEqual(table.rows.map(\.app.name), ["A", "B", "C"])
        XCTAssertEqual(table.rows.map(\.isGone), [true, false, false])
        XCTAssertEqual(table.cells(of: table.rows[0])[0].text, "—")
        XCTAssertEqual(table.cells(of: table.rows[1])[0].text, "90%")
        table.hold(false)
        XCTAssertEqual(table.rows.map(\.app.name), ["C", "B"])
    }
}
