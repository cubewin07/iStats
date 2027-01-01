import XCTest
@testable import iStatsCore

final class ProcessRankingTests: XCTestCase {

    func testNewPIDReturnsZeroCPU() {
        let now = Date()
        let snap = RawProcessSnapshot(
            pid: 101,
            name: "NewApp",
            totalCpuTimeNs: 500_000_000,
            physicalFootprintBytes: 50_000_000,
            timestamp: now
        )

        let (sample, newRecords) = ProcessRanking.rankProcesses(
            currentSnapshots: [snap],
            previousRecords: [:]
        )

        XCTAssertEqual(sample.topCPU.count, 1)
        XCTAssertEqual(sample.topCPU.first?.cpuPercent, 0.0)
        XCTAssertEqual(sample.topMemory.first?.memoryBytes, 50_000_000)
        XCTAssertEqual(newRecords[101]?.totalCpuTimeNs, 500_000_000)
    }

    func testSteadyLoadCalculatesAccuratePercentage() {
        let t0 = Date(timeIntervalSince1970: 1000.0)
        let t1 = Date(timeIntervalSince1970: 1002.0) // 2.0s delta

        let prevRecords: [Int32: ProcessCPURecord] = [
            201: ProcessCPURecord(totalCpuTimeNs: 1_000_000_000, timestamp: t0)
        ]

        // Consumed 1.0s of CPU time over 2.0s wall time -> 50% CPU
        let currentSnap = RawProcessSnapshot(
            pid: 201,
            name: "ActiveApp",
            totalCpuTimeNs: 2_000_000_000,
            physicalFootprintBytes: 120_000_000,
            timestamp: t1
        )

        let (sample, _) = ProcessRanking.rankProcesses(
            currentSnapshots: [currentSnap],
            previousRecords: prevRecords
        )

        XCTAssertEqual(sample.topCPU.first?.cpuPercent ?? 0, 50.0, accuracy: 0.01)
    }

    func testCounterResetOrPIDReuseNeverYieldsNegative() {
        let t0 = Date(timeIntervalSince1970: 1000.0)
        let t1 = Date(timeIntervalSince1970: 1002.0)

        // Previous PID had high CPU time
        let prevRecords: [Int32: ProcessCPURecord] = [
            301: ProcessCPURecord(totalCpuTimeNs: 50_000_000_000, timestamp: t0)
        ]

        // PID was reused or counter reset to a lower value
        let currentSnap = RawProcessSnapshot(
            pid: 301,
            name: "ReusedPIDApp",
            totalCpuTimeNs: 1_000_000,
            physicalFootprintBytes: 20_000_000,
            timestamp: t1
        )

        let (sample, _) = ProcessRanking.rankProcesses(
            currentSnapshots: [currentSnap],
            previousRecords: prevRecords
        )

        XCTAssertEqual(sample.topCPU.first?.cpuPercent, 0.0)
    }

    func testTieBreakingDeterministicByPID() {
        let items = [
            ProcessInfoItem(pid: 500, name: "AppB", cpuPercent: 25.0, memoryBytes: 100),
            ProcessInfoItem(pid: 200, name: "AppA", cpuPercent: 25.0, memoryBytes: 100)
        ]

        let top = ProcessRanking.topN(items: items, by: .cpu, limit: 2)
        XCTAssertEqual(top.first?.pid, 200)
        XCTAssertEqual(top.last?.pid, 500)
    }

    func testLimitGreaterThanCountReturnsAllAvailable() {
        let items = [
            ProcessInfoItem(pid: 1, name: "App1", cpuPercent: 10.0, memoryBytes: 200),
            ProcessInfoItem(pid: 2, name: "App2", cpuPercent: 20.0, memoryBytes: 100)
        ]

        let top = ProcessRanking.topN(items: items, by: .memory, limit: 10)
        XCTAssertEqual(top.count, 2)
        XCTAssertEqual(top.first?.pid, 1)
        XCTAssertEqual(top.last?.pid, 2)
    }

    func testGroupChildrenAggregatesUnderSameBundleID() {
        let t0 = Date(timeIntervalSince1970: 1000.0)
        let t1 = Date(timeIntervalSince1970: 1001.0)

        let prevRecords: [Int32: ProcessCPURecord] = [
            10: ProcessCPURecord(totalCpuTimeNs: 1_000_000_000, timestamp: t0),
            11: ProcessCPURecord(totalCpuTimeNs: 1_000_000_000, timestamp: t0)
        ]

        let snaps = [
            RawProcessSnapshot(
                pid: 10,
                name: "Safari",
                bundleID: "com.apple.Safari",
                totalCpuTimeNs: 1_200_000_000, // +20%
                physicalFootprintBytes: 200_000_000,
                timestamp: t1
            ),
            RawProcessSnapshot(
                pid: 11,
                name: "com.apple.WebKit.WebContent",
                bundleID: "com.apple.Safari",
                totalCpuTimeNs: 1_300_000_000, // +30%
                physicalFootprintBytes: 300_000_000,
                timestamp: t1
            )
        ]

        let (sample, _) = ProcessRanking.rankProcesses(
            currentSnapshots: snaps,
            previousRecords: prevRecords,
            limit: 5,
            groupChildren: true
        )

        XCTAssertEqual(sample.topCPU.count, 1)
        XCTAssertEqual(sample.topCPU.first?.name, "Safari")
        XCTAssertEqual(sample.topCPU.first?.cpuPercent ?? 0, 50.0, accuracy: 0.1)
        XCTAssertEqual(sample.topMemory.first?.memoryBytes, 500_000_000)
    }

    // MARK: - Task 10.4

    private let t0 = Date(timeIntervalSince1970: 1000)

    private func snapshot(cpuNs: UInt64 = 0, read: UInt64, write: UInt64, energy: UInt64 = 0, startTime: UInt64 = 1) -> RawProcessSnapshot {
        RawProcessSnapshot(
            pid: 40, name: "tool", totalCpuTimeNs: cpuNs, physicalFootprintBytes: 1,
            diskReadBytes: read, diskWriteBytes: write, energyNanojoules: energy, timestamp: t0 + 2, startTime: startTime
        )
    }

    private let previous = ProcessCPURecord(
        totalCpuTimeNs: 1_000_000_000, diskReadBytes: 1000, diskWriteBytes: 5000,
        energyNanojoules: 1_000_000_000, startTime: 1, timestamp: Date(timeIntervalSince1970: 1000)
    )

    func testReadsAndWritesStayApart() throws {
        let app = try XCTUnwrap(ProcessRanking.appUsage(
            currentSnapshots: [snapshot(read: 3000, write: 5400)], previousRecords: [40: previous]
        ).first)
        XCTAssertEqual(app.diskReadBytesPerSec, 1000)
        XCTAssertEqual(app.diskWriteBytesPerSec, 200)
        XCTAssertEqual(app.diskBytesPerSec, 1200)
    }

    func testCounterThatGoesBackwardsGivesZeroWithoutHidingTheOther() throws {
        let app = try XCTUnwrap(ProcessRanking.appUsage(
            currentSnapshots: [snapshot(cpuNs: 5, read: 10, write: 5400, energy: 5)], previousRecords: [40: previous]
        ).first)
        XCTAssertEqual(app.cpuPercent, 0)
        XCTAssertEqual(app.energyWatts, 0)
        XCTAssertEqual(app.diskReadBytesPerSec, 0)
        XCTAssertEqual(app.diskWriteBytesPerSec, 200)
    }

    func testReusedProcessIDGivesZeroEvenWhenCountersAreHigher() throws {
        let reused = snapshot(cpuNs: 9_000_000_000, read: 90_000, write: 90_000, energy: 9_000_000_000, startTime: 2)
        let (sample, records) = ProcessRanking.rankProcesses(currentSnapshots: [reused], previousRecords: [40: previous])
        let row = try XCTUnwrap(sample.topCPU.first)
        XCTAssertEqual(row.cpuPercent, 0)
        XCTAssertTrue(sample.topDisk.isEmpty)
        XCTAssertTrue(sample.topEnergy.isEmpty)
        XCTAssertEqual(records[40]?.startTime, 2)
    }

    /// The lists as they were built before `AppUsage`, written out for one mixed set of processes.
    func testTopListsAreUnchanged() {
        let dia = "/Applications/Dia.app"
        func snap(_ pid: Int32, _ name: String, _ bundleID: String? = nil, cpu: UInt64, memory: UInt64, disk: UInt64 = 0,
                  energy: UInt64 = 0, gpu: UInt64 = 0, path: String? = nil) -> RawProcessSnapshot {
            RawProcessSnapshot(
                pid: pid, name: name, bundleID: bundleID, totalCpuTimeNs: cpu * 10_000_000, physicalFootprintBytes: memory,
                diskReadBytes: disk / 2, diskWriteBytes: disk / 2, energyNanojoules: energy * 1_000_000_000,
                timestamp: t0 + 1, gpuTimeNs: gpu * 10_000_000, appPath: path
            )
        }
        let snapshots = [
            snap(90, "Dia", cpu: 10, memory: 100, disk: 200, energy: 1, gpu: 70, path: dia),
            snap(20, "Dia", "browser.dia", cpu: 30, memory: 200, energy: 2, gpu: 60, path: dia),
            snap(31, "node", cpu: 25, memory: 90, disk: 400),
            snap(30, "node", cpu: 25, memory: 80),
            snap(50, "Mail", "com.apple.mail", cpu: 5, memory: 250, path: "/System/Applications/Mail.app"),
            snap(51, "Mail Web", "com.apple.mail", cpu: 5, memory: 10),
            snap(60, "tiny", cpu: 0, memory: 1),
            snap(61, "tinier", cpu: 1, memory: 1, energy: 3)
        ]
        let records = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.pid, ProcessCPURecord(totalCpuTimeNs: 0, timestamp: t0)) })
        let (sample, _) = ProcessRanking.rankProcesses(currentSnapshots: snapshots, previousRecords: records)

        XCTAssertEqual(sample.topCPU.map(\.pid), [20, 30, 31, 50, 51])
        XCTAssertEqual(sample.topCPU.map(\.cpuPercent), [40, 25, 25, 5, 5])
        XCTAssertEqual(sample.topCPU.map(\.name), ["Dia", "node", "node", "Mail", "Mail Web"])
        XCTAssertEqual(sample.topCPU.first?.bundleID, "browser.dia")
        XCTAssertEqual(sample.topCPU.first?.appPath, dia)
        XCTAssertEqual(sample.topMemory.map(\.pid), [20, 50, 31, 30, 51])
        XCTAssertEqual(sample.topDisk.map(\.pid), [31, 20])
        XCTAssertEqual(sample.topDisk.map(\.diskBytesPerSec), [400, 200])
        XCTAssertEqual(sample.topEnergy.map(\.pid), [20, 61])
        XCTAssertEqual(sample.topGPU.map(\.gpuPercent), [100])
    }
}
