import XCTest
@testable import iStatsCore

final class RedesignCoreTests: XCTestCase {
    func testMinuteSeriesBucketsAndMerges() {
        var series = MinuteSeries()
        series.add(timestamp: 600, value: 10)
        series.add(timestamp: 630, value: 30)
        series.add(timestamp: 660, value: 50)
        series.add(timestamp: 10, value: 999) // older than the open minute: ignored
        let reference = Date(timeIntervalSince1970: 700)

        let fine = series.buckets(duration: 3600, bucketWidth: 60, referenceDate: reference)
        XCTAssertEqual(fine.map(\.mean), [20, 50])
        XCTAssertEqual(fine.first?.min, 10)
        XCTAssertEqual(fine.first?.max, 30)

        let merged = series.buckets(duration: 3600, bucketWidth: 600, referenceDate: reference)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.max, 50)
    }

    func testStoreKeepsLongHistoryBeyondRawCapacityAndClears() {
        var store = MetricsStore(scalarCapacity: 5)
        for i in 0..<600 {
            store.record(
                category: .gpu,
                value: GPUSample(utilization: 40),
                timestamp: Date(timeIntervalSince1970: Double(i))
            )
        }
        let reference = Date(timeIntervalSince1970: 600)
        XCTAssertEqual(store.scalarCount(for: .gpuUtilization), 5)
        XCTAssertEqual(store.longHistory(for: .gpuUtilization, duration: 3600, bucketWidth: 60, referenceDate: reference).count, 10)
        store.clear(category: .gpu)
        XCTAssertTrue(store.longHistory(for: .gpuUtilization, duration: 3600, bucketWidth: 60, referenceDate: reference).isEmpty)
    }

    func testFansShareTheThermalsPage() {
        XCTAssertEqual(PanelDestination.category(.fan).page, .category(.thermal))
        let pages = PanelDestination.pageCategories(enabled: [.fan, .cpu, .power], hasBattery: false)
        XCTAssertEqual(pages, [.cpu, .thermal])
    }

    func testPageSteppingWraps() {
        let pages = PanelDestination.pages(enabled: [.cpu, .memory])
        XCTAssertEqual(PanelDestination.overview.stepped(by: -1, in: pages), .category(.memory))
        XCTAssertEqual(PanelDestination.category(.memory).stepped(by: 1, in: pages), .overview)
    }

    func testVerdictPicksWorstTileAndNamesTheApp() {
        func tile(_ category: MetricCategory, _ status: StatusLevel) -> OverviewTileModel {
            OverviewTileModel(
                category: category, displayName: "", symbolName: "", headline: "", unit: "",
                spark: [], status: status, hasData: true
            )
        }
        XCTAssertEqual(HealthVerdict.make(tiles: [tile(.cpu, .elevated)]), .allGood)
        let verdict = HealthVerdict.make(
            tiles: [tile(.cpu, .warning), tile(.memory, .critical)],
            topProcess: [.memory: "Xcode 8.2 GB"]
        )
        XCTAssertEqual(verdict.category, .memory)
        XCTAssertEqual(verdict.detail, "Xcode 8.2 GB")
    }

    func testProcessRankingReportsDiskRateAndWatts() {
        let start = Date(timeIntervalSince1970: 0)
        let (sample, _) = ProcessRanking.rankProcesses(
            currentSnapshots: [
                RawProcessSnapshot(pid: 1, name: "a", totalCpuTimeNs: 0, physicalFootprintBytes: 0,
                                   diskBytes: 3000, energyNanojoules: 4_000_000_000,
                                   timestamp: start.addingTimeInterval(2))
            ],
            previousRecords: [1: ProcessCPURecord(totalCpuTimeNs: 0, diskBytes: 1000, energyNanojoules: 0, timestamp: start)]
        )
        XCTAssertEqual(sample.topDisk.first?.diskBytesPerSec, 1000)
        XCTAssertEqual(sample.topEnergy.first?.energyWatts, 2)
    }

    func testMigrationMovesFanDestinationAndDropsTabMemory() {
        let suite = "istats.v3.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(2, forKey: PreferencesStore.Keys.schemaVersion)
        defaults.set("fan", forKey: PreferencesStore.Keys.lastPanelDestination)
        defaults.set(["cpu": "detail"], forKey: PreferencesStore.Keys.categoryLastTabs)

        PreferencesMigration.migrate(defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: PreferencesStore.Keys.lastPanelDestination), "thermal")
        XCTAssertNil(defaults.object(forKey: PreferencesStore.Keys.categoryLastTabs))
        XCTAssertEqual(defaults.integer(forKey: PreferencesStore.Keys.schemaVersion), 3)
    }

    func testClusterFrequencyWeighsActiveStatesOnly() {
        let clocks: [UInt32] = [1_000_000, 3_000_000]
        XCTAssertEqual(ClusterFrequency.averageHz(residencies: [50, 50, 10, 10], frequenciesKHz: clocks), 2_000_000_000)
        XCTAssertNil(ClusterFrequency.averageHz(residencies: [50, 50, 0, 0], frequenciesKHz: clocks))
        XCTAssertNil(ClusterFrequency.averageHz(residencies: [10], frequenciesKHz: clocks))
    }


    func testGPUShareComesFromTimeDeltaAndIgnoresAShrinkingCounter() {
        let start = Date(timeIntervalSince1970: 0)
        func snapshot(_ gpu: UInt64, _ time: Date) -> RawProcessSnapshot {
            RawProcessSnapshot(pid: 7, name: "Game", totalCpuTimeNs: 0, physicalFootprintBytes: 1, timestamp: time, gpuTimeNs: gpu)
        }
        let first = ProcessRanking.rankProcesses(currentSnapshots: [snapshot(1_000_000_000, start)], previousRecords: [:])
        XCTAssertTrue(first.sample.topGPU.isEmpty)

        let second = ProcessRanking.rankProcesses(
            currentSnapshots: [snapshot(2_000_000_000, start + 2)], previousRecords: first.newRecords
        )
        XCTAssertEqual(second.sample.topGPU.first?.gpuPercent ?? 0, 50, accuracy: 0.001)

        let third = ProcessRanking.rankProcesses(currentSnapshots: [snapshot(5, start + 4)], previousRecords: second.newRecords)
        XCTAssertTrue(third.sample.topGPU.isEmpty)
    }


    func testDiskHealthParsesTheSMARTLog() throws {
        var log = [UInt8](repeating: 0, count: 512)
        log[1] = 0x3F; log[2] = 0x01  // 319 K
        log[3] = 100
        log[5] = 2
        log[48] = 2                   // two data units
        log[128] = 0x10; log[129] = 0x01

        let health = try XCTUnwrap(DiskHealth(smartLog: log))
        XCTAssertEqual(health.temperatureCelsius, 46)
        XCTAssertEqual(health.availableSparePercent, 100)
        XCTAssertEqual(health.percentageUsed, 2)
        XCTAssertEqual(health.bytesWritten, 1_024_000)
        XCTAssertEqual(health.powerOnHours, 272)
        XCTAssertFalse(health.needsAttention)
        XCTAssertNil(DiskHealth(smartLog: [0, 1]))
    }

}
