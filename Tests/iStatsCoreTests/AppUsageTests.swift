import XCTest
@testable import iStatsCore

final class AppUsageTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1000)
    private let dia = "/Applications/Dia.app"

    private func snapshot(
        _ pid: Int32, _ name: String, bundleID: String? = nil, memory: UInt64 = 50_000_000,
        cpuNs: UInt64 = 0, read: UInt64 = 0, write: UInt64 = 0, energy: UInt64 = 0, gpuNs: UInt64 = 0,
        appPath: String? = nil, processName: String? = nil, startTime: UInt64 = 0, main: Bool = false
    ) -> RawProcessSnapshot {
        RawProcessSnapshot(
            pid: pid, name: name, bundleID: bundleID, totalCpuTimeNs: cpuNs, physicalFootprintBytes: memory,
            diskReadBytes: read, diskWriteBytes: write, energyNanojoules: energy, timestamp: start + 2,
            gpuTimeNs: gpuNs, appPath: appPath, processName: processName, startTime: startTime,
            startDate: Date(timeIntervalSince1970: Double(startTime)), isMainProcess: main
        )
    }

    private func zeroRecord(startTime: UInt64 = 0) -> ProcessCPURecord {
        ProcessCPURecord(totalCpuTimeNs: 0, startTime: startTime, timestamp: start)
    }

    func testHelpersAreAddedToTheirAppAndListedAsParts() throws {
        let apps = ProcessRanking.appUsage(
            currentSnapshots: [
                snapshot(3, "Dia", bundleID: "browser.dia", memory: 100, cpuNs: 200_000_000, read: 10, write: 2000,
                         energy: 1_000_000_000, gpuNs: 100_000_000, appPath: dia, processName: "Dia Helper", startTime: 5),
                snapshot(9, "Dia", bundleID: "browser.dia", memory: 300, cpuNs: 1_000_000_000, read: 4000, write: 20,
                         energy: 3_000_000_000, gpuNs: 300_000_000, appPath: dia, processName: "Dia", startTime: 7, main: true),
                snapshot(4, "Dia", bundleID: "browser.dia", memory: 200, appPath: dia, processName: "Dia Helper", startTime: 8)
            ],
            previousRecords: [3: zeroRecord(startTime: 5), 9: zeroRecord(startTime: 7), 4: zeroRecord(startTime: 8)]
        )
        XCTAssertEqual(apps.count, 1)
        let app = try XCTUnwrap(apps.first)
        XCTAssertEqual(app.id, "browser.dia")
        XCTAssertEqual(app.appPath, dia)
        XCTAssertEqual(app.mainPID, 9, "The app's own executable, not the oldest or lowest process")
        XCTAssertEqual(app.startDate, Date(timeIntervalSince1970: 7))
        XCTAssertEqual(app.parts.map(\.pid), [9, 4, 3], "Most memory first")
        XCTAssertEqual(app.parts.map(\.name), ["Dia", "Dia Helper", "Dia Helper"])

        XCTAssertEqual(app.cpuPercent, 60, accuracy: 0.001)
        XCTAssertEqual(app.memoryBytes, 600)
        XCTAssertEqual(app.diskReadBytesPerSec, 2005)
        XCTAssertEqual(app.diskWriteBytesPerSec, 1010)
        XCTAssertEqual(app.diskBytesPerSec, 3015)
        XCTAssertEqual(app.energyWatts, 2, accuracy: 0.001)
        XCTAssertEqual(app.gpuPercent, 20, accuracy: 0.001)

        XCTAssertEqual(app.cpuPercent, app.parts.map(\.cpuPercent).reduce(0, +), accuracy: 0.001)
        XCTAssertEqual(app.memoryBytes, app.parts.map(\.memoryBytes).reduce(0, +))
        XCTAssertEqual(app.diskReadBytesPerSec, app.parts.map(\.diskReadBytesPerSec).reduce(0, +))
        XCTAssertEqual(app.diskWriteBytesPerSec, app.parts.map(\.diskWriteBytesPerSec).reduce(0, +))
        XCTAssertEqual(app.energyWatts, app.parts.map(\.energyWatts).reduce(0, +), accuracy: 0.001)
        XCTAssertEqual(app.gpuPercent, app.parts.map(\.gpuPercent).reduce(0, +), accuracy: 0.001)
    }

    func testOrderIsStableWhenValuesTie() {
        let snapshots = [
            snapshot(5, "b"), snapshot(1, "c"), snapshot(8, "a"),
            snapshot(12, "Dia", appPath: dia), snapshot(11, "Dia", appPath: dia)
        ]
        let expected = ProcessRanking.appUsage(currentSnapshots: snapshots, previousRecords: [:])
        XCTAssertEqual(expected.map(\.id), [dia, "a", "b", "c"])
        XCTAssertEqual(expected.first?.parts.map(\.pid), [11, 12])
        for _ in 0..<20 {
            XCTAssertEqual(ProcessRanking.appUsage(currentSnapshots: snapshots.shuffled(), previousRecords: [:]), expected)
        }
    }

    func testIDFallsBackFromBundleIDToPathToName() {
        let apps = ProcessRanking.appUsage(
            currentSnapshots: [
                snapshot(1, "One", bundleID: "com.one", appPath: "/Applications/One.app"),
                snapshot(2, "Two", appPath: "/Applications/Two.app"),
                snapshot(3, "node"),
                snapshot(4, "node")
            ],
            previousRecords: [:]
        )
        XCTAssertEqual(Set(apps.map(\.id)), ["com.one", "/Applications/Two.app", "node"])
        XCTAssertEqual(apps.first { $0.id == "node" }?.parts.map(\.pid), [3, 4])
    }

    func testTwoCopiesOfAnAppStayApartWithDifferentIDs() {
        let snapshots = [
            snapshot(1, "Xcode", bundleID: "com.apple.dt.Xcode", appPath: "/Applications/Xcode-beta.app", startTime: 20),
            snapshot(2, "Xcode", bundleID: "com.apple.dt.Xcode", appPath: "/Applications/Xcode.app", startTime: 10)
        ]
        let apps = ProcessRanking.appUsage(currentSnapshots: snapshots, previousRecords: [:])
        XCTAssertEqual(apps.first { $0.mainPID == 2 }?.id, "com.apple.dt.Xcode", "The one that started first")
        XCTAssertEqual(apps.first { $0.mainPID == 1 }?.id, "/Applications/Xcode-beta.app")
    }

    func testIdleSmallAppsAreCountedButNotListed() {
        let (sample, _) = ProcessRanking.rankProcesses(
            currentSnapshots: [
                snapshot(1, "idle", memory: 1_000_000),
                snapshot(2, "large", memory: 10_000_000),
                snapshot(3, "writer", memory: 1_000_000, write: 10),
                snapshot(4, "reader", memory: 1_000_000, read: 10),
                snapshot(5, "worker", memory: 1_000_000, cpuNs: 2_000_000),
                snapshot(6, "powered", memory: 1_000_000, energy: 10),
                snapshot(7, "drawing", memory: 1_000_000, gpuNs: 10),
                snapshot(8, "almost idle", memory: 1_000_000, cpuNs: 1_000_000)
            ],
            previousRecords: Dictionary(uniqueKeysWithValues: (1...8).map { (Int32($0), zeroRecord()) })
        )
        XCTAssertEqual(Set(sample.apps.map(\.name)), ["large", "writer", "reader", "worker", "powered", "drawing"])
        XCTAssertEqual(sample.negligibleAppCount, 2)
    }

    func testOwnerSeparatesMacOSFromTheUsersApps() {
        func owner(_ path: String?, app: String? = nil, mine: Bool = true) -> AppUsage.Owner {
            AppUsage.owner(executablePath: path, appPath: app, belongsToUser: mine)
        }
        XCTAssertEqual(owner("\(dia)/Contents/MacOS/Dia", app: dia), .user)
        XCTAssertEqual(owner("/opt/homebrew/bin/node"), .user)
        XCTAssertEqual(owner("/usr/bin/yes"), .user)
        XCTAssertEqual(owner("/System/Applications/Calculator.app/Contents/MacOS/Calculator", app: "/System/Applications/Calculator.app"), .user)
        // Safari lives in a sealed volume; its web content is counted towards it.
        XCTAssertEqual(owner("/System/Library/Frameworks/WebKit.framework/x", app: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"), .user)

        XCTAssertEqual(owner("/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", app: "/System/Library/CoreServices/Finder.app"), .system)
        XCTAssertEqual(owner("/usr/libexec/trustd"), .system)
        XCTAssertEqual(owner("/usr/sbin/cfprefsd"), .system)
        XCTAssertEqual(owner(nil), .system)
        XCTAssertEqual(owner("\(dia)/Contents/MacOS/Dia", app: dia, mine: false), .system)
    }
}
