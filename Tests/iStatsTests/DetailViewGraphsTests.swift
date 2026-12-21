import XCTest
import SwiftUI
@testable import iStatsCore
@testable import iStats

@MainActor
final class DetailViewGraphsTests: XCTestCase {
    // MARK: - MetricsCoordinator Tests

    func testMetricsCoordinatorInitialization() {
        let scheduler = SampleScheduler()
        let store = MetricsStore()
        let defaults = UserDefaults(suiteName: "iStats.test.coordinator.\(UUID().uuidString)")!
        let prefs = PreferencesStore(userDefaults: defaults)

        let coordinator = MetricsCoordinator(scheduler: scheduler, store: store, preferencesStore: prefs)

        XCTAssertNil(coordinator.latestCPU)
        XCTAssertNil(coordinator.latestMemory)
        XCTAssertTrue(coordinator.cpuHistory.isEmpty)
        XCTAssertTrue(coordinator.memoryHistory.isEmpty)
        XCTAssertFalse(coordinator.isRunning)
    }

    func testMetricsCoordinatorHandlesReadings() {
        let coordinator = MetricsCoordinator(
            scheduler: SampleScheduler(),
            store: MetricsStore(),
            preferencesStore: PreferencesStore(userDefaults: UserDefaults(suiteName: "iStats.test.\(UUID().uuidString)")!)
        )

        let cpuSample = CPUSample(
            totalUsage: 25.5,
            perCore: [20.0, 31.0],
            user: 15.0,
            system: 10.5,
            idle: 74.5,
            loadAverage: LoadAverage(oneMinute: 1.5, fiveMinute: 1.2, fifteenMinute: 0.9),
            frequencyHz: 3_200_000_000
        )
        let cpuReading = MetricReading.cpu(Sample(value: cpuSample, timestamp: Date(), availability: .available))
        coordinator.handleReading(cpuReading)

        XCTAssertNotNil(coordinator.latestCPU)
        XCTAssertEqual(coordinator.latestCPU?.value.totalUsage, 25.5)
        XCTAssertEqual(coordinator.cpuHistory.count, 1)

        let memSample = MemorySample(
            total: 16 * 1024 * 1024 * 1024,
            used: 10 * 1024 * 1024 * 1024,
            free: 6 * 1024 * 1024 * 1024,
            wired: 3 * 1024 * 1024 * 1024,
            compressed: 2 * 1024 * 1024 * 1024,
            cached: 4 * 1024 * 1024 * 1024,
            swapUsed: 512 * 1024 * 1024,
            pressure: .normal
        )
        let memReading = MetricReading.memory(Sample(value: memSample, timestamp: Date(), availability: .available))
        coordinator.handleReading(memReading)

        XCTAssertNotNil(coordinator.latestMemory)
        XCTAssertEqual(coordinator.latestMemory?.value.total, 16 * 1024 * 1024 * 1024)
        XCTAssertEqual(coordinator.memoryHistory.count, 1)
    }

    func testFallbackOverviewViewRendering() {
        let view = PanelFactory.makePanelView(destination: .overview)
        let hosting = NSHostingView(rootView: AnyView(view))
        hosting.frame = CGRect(x: 0, y: 0, width: Instrument.Size.panelWidth, height: Instrument.Size.maxHeight)
        XCTAssertNotNil(hosting)
    }

    // MARK: - Network & Disk Coordinator & View Tests

    func testMetricsCoordinatorHandlesNetworkAndDiskReadings() {
        let coordinator = MetricsCoordinator(
            scheduler: SampleScheduler(),
            store: MetricsStore(),
            preferencesStore: PreferencesStore(userDefaults: UserDefaults(suiteName: "iStats.test.netdisk.\(UUID().uuidString)")!)
        )

        let netSample = NetworkSample(interfaces: [
            InterfaceThroughput(
                interfaceName: "en0",
                bytesInPerSec: 1024 * 500,
                bytesOutPerSec: 1024 * 100,
                totalBytesIn: 1024 * 1024 * 50,
                totalBytesOut: 1024 * 1024 * 10
            )
        ])
        let netReading = MetricReading.network(Sample(value: netSample, timestamp: Date(), availability: .available))
        coordinator.handleReading(netReading)

        XCTAssertNotNil(coordinator.latestNetwork)
        XCTAssertEqual(coordinator.latestNetwork?.value.totalBytesInPerSec, 1024 * 500)
        XCTAssertEqual(coordinator.latestNetwork?.value.totalBytesOutPerSec, 1024 * 100)
        XCTAssertEqual(coordinator.networkHistory.count, 1)

        let diskSample = DiskSample(
            volumes: [
                VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 1_000_000_000_000, used: 400_000_000_000, free: 600_000_000_000)
            ],
            io: DiskIO(bytesReadPerSec: 5_000_000, bytesWrittenPerSec: 2_000_000, readOpsPerSec: 150, writeOpsPerSec: 60)
        )
        let diskReading = MetricReading.disk(Sample(value: diskSample, timestamp: Date(), availability: .available))
        coordinator.handleReading(diskReading)

        XCTAssertNotNil(coordinator.latestDisk)
        XCTAssertEqual(coordinator.latestDisk?.value.volumes.count, 1)
        XCTAssertEqual(coordinator.latestDisk?.value.io?.bytesReadPerSec, 5_000_000)
        XCTAssertEqual(coordinator.diskHistory.count, 1)
    }

    // MARK: - Power & Battery Coordinator & View Tests (Requirements 8.1-8.4, 10.1)

    func testMetricsCoordinatorHandlesPowerReadings() {
        let coordinator = MetricsCoordinator(
            scheduler: SampleScheduler(),
            store: MetricsStore(),
            preferencesStore: PreferencesStore(userDefaults: UserDefaults(suiteName: "iStats.test.powercoord.\(UUID().uuidString)")!)
        )

        let powerSample = PowerSample(
            hasBattery: true,
            charge: 85.0,
            state: .discharging,
            timeRemaining: 7200.0,
            cycleCount: 120,
            condition: "Normal",
            designCapacity: 6000,
            currentMaxCapacity: 5700,
            powerDrawWatts: 12.5,
            adapterWatts: nil
        )
        let powerReading = MetricReading.power(Sample(value: powerSample, timestamp: Date(), availability: .available))
        coordinator.handleReading(powerReading)

        XCTAssertNotNil(coordinator.latestPower)
        XCTAssertEqual(coordinator.latestPower?.value.charge, 85.0)
        XCTAssertEqual(coordinator.latestPower?.value.state, .discharging)
        XCTAssertEqual(coordinator.latestPower?.value.powerDrawWatts, 12.5)
        XCTAssertEqual(coordinator.powerHistory.count, 1)
    }

    // MARK: - TrendChartMath and TrendChart Tests

    func testTrendChartMathStatsComputation() {
        XCTAssertNil(TrendChartMath.computeStats(for: []))

        let stats = TrendChartMath.computeStats(for: [10.0, 50.0, 30.0, 20.0])
        XCTAssertNotNil(stats)
        XCTAssertEqual(stats?.min, 10.0)
        XCTAssertEqual(stats?.max, 50.0)
        XCTAssertEqual(stats?.avg, 27.5)
        XCTAssertEqual(stats?.now, 20.0)
    }

    func testTrendChartMathHoverIndex() {
        XCTAssertNil(TrendChartMath.hoverIndex(for: 50, totalWidth: 0, count: 10))
        XCTAssertNil(TrendChartMath.hoverIndex(for: 50, totalWidth: 100, count: 0))

        XCTAssertEqual(TrendChartMath.hoverIndex(for: 0, totalWidth: 100, count: 11), 0)
        XCTAssertEqual(TrendChartMath.hoverIndex(for: 50, totalWidth: 100, count: 11), 5)
        XCTAssertEqual(TrendChartMath.hoverIndex(for: 100, totalWidth: 100, count: 11), 10)
    }

    func testTrendChartMathRelativeTimeFormatting() {
        XCTAssertEqual(TrendChartMath.formatRelativeTime(secondsAgo: 0), "0s ago")
        XCTAssertEqual(TrendChartMath.formatRelativeTime(secondsAgo: 14), "14s ago")
        XCTAssertEqual(TrendChartMath.formatRelativeTime(secondsAgo: 120), "2m ago")
        XCTAssertEqual(TrendChartMath.formatRelativeTime(secondsAgo: 150), "2m 30s ago")
        XCTAssertEqual(TrendChartMath.formatRelativeTime(secondsAgo: 7200), "2h ago")
    }

    func testTrendChartMathMaxBoundCeiling() {
        XCTAssertEqual(TrendChartMath.computeMaxBound(values: [20, 40], fixedMax: 100), 100.0)
        XCTAssertEqual(TrendChartMath.computeMaxBound(values: [0, 0], fixedMax: nil, floor: 5.0), 5.0)
        XCTAssertEqual(TrendChartMath.computeMaxBound(values: [100.0], fixedMax: nil, floor: 1.0), 115.0, accuracy: 0.001)
    }

    func testLiveChartRenderModes() {
        let singleChart = LiveChart(
            category: .cpu,
            mode: .single(values: [10, 20, 30], color: .blue),
            height: 60
        )
        let singleHost = NSHostingView(rootView: singleChart)
        singleHost.frame = CGRect(x: 0, y: 0, width: 330, height: 80)
        singleHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(singleHost.fittingSize.height, 40)

        let stackedChart = LiveChart(
            category: .cpu,
            mode: .stacked(primary: [10, 20], secondary: [5, 10], primaryColor: .blue, secondaryColor: .red),
            height: 60
        )
        let stackedHost = NSHostingView(rootView: stackedChart)
        stackedHost.frame = CGRect(x: 0, y: 0, width: 330, height: 60)
        stackedHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(stackedHost.fittingSize.height, 40)

        let mirroredChart = LiveChart(
            category: .network,
            mode: .mirrored(top: [100, 200], bottom: [50, 80], topColor: .indigo, bottomColor: .pink),
            height: 140
        )
        let mirroredHost = NSHostingView(rootView: mirroredChart)
        mirroredHost.frame = CGRect(x: 0, y: 0, width: 330, height: 160)
        mirroredHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(mirroredHost.fittingSize.height, 80)
    }
}
