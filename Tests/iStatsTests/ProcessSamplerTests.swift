import XCTest
@testable import iStats
@testable import iStatsCore

final class ProcessSamplerTests: XCTestCase {

    func testProcessSamplerLiveSampling() {
        let sampler = ProcessSampler()
        // First sample establishes previous CPU times
        let firstSample = sampler.sample()
        XCTAssertNotNil(firstSample)

        // Small busy loop or sleep to accrue measurable time
        usleep(100_000) // 100 ms

        // Second sample computes delta CPU percentage
        let secondSample = sampler.sample()
        XCTAssertFalse(secondSample.topMemory.isEmpty, "Top memory processes should not be empty")

        for item in secondSample.topCPU {
            XCTAssertGreaterThan(item.pid, 0)
            XCTAssertFalse(item.name.isEmpty)
            XCTAssertGreaterThanOrEqual(item.cpuPercent, 0.0)
        }

        for item in secondSample.topMemory {
            XCTAssertGreaterThan(item.pid, 0)
            XCTAssertFalse(item.name.isEmpty)
            XCTAssertGreaterThan(item.memoryBytes, 0)
        }
    }

    /// Background recording runs one pass every 30 s for as long as the app does (ADR 0014).
    func testBackgroundRecordingCostsLessThanAFifthOfAPercent() {
        let sampler = ProcessSampler()
        _ = sampler.sample(appMap: [:])

        func threadCPUSeconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
        let passes = 10
        let start = threadCPUSeconds()
        var last: ProcessSample?
        for _ in 0..<passes {
            usleep(50_000)
            last = sampler.sample(appMap: [:])
        }
        let perPass = (threadCPUSeconds() - start) / Double(passes)
        let percent = perPass / AppHistory.sampleInterval * 100
        print(String(format: "Background app recording: %.1f ms per pass, %.3f%% average CPU", perPass * 1000, percent))
        if ProcessInfo.processInfo.environment["ISTATS_PRINT_APPS"] != nil {
            for app in last?.topMemory ?? [] { print("  \(app.name)  \(app.memoryBytes / 1_048_576) MB  \(app.appPath ?? "-")") }
        }
        XCTAssertLessThan(percent, 0.2)
    }

    @MainActor
    func testRecordingFeedsHistoryAndCanBeTurnedOff() {
        let suite = "test.istats.history.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = PreferencesStore(userDefaults: defaults)
        let coordinator = MetricsCoordinator(preferencesStore: preferences)
        let sample = ProcessSample(topCPU: [ProcessInfoItem(pid: 1, name: "Xcode", cpuPercent: 50)], topMemory: [])

        coordinator.recordAppMoment(sample)
        XCTAssertEqual(coordinator.appHistory.count, 1)

        preferences.recordsAppHistory = false
        coordinator.recordAppMoment(sample, at: Date().addingTimeInterval(60))
        XCTAssertEqual(coordinator.appHistory.count, 1)

        coordinator.clearAppHistory()
        XCTAssertEqual(coordinator.appHistory.count, 0)
    }

    @MainActor
    func testCoordinatorProcessDemandManagement() {
        let coordinator = MetricsCoordinator.shared

        coordinator.startProcessDemand()
        coordinator.startProcessDemand()
        // Active demand is running

        coordinator.stopProcessDemand()
        coordinator.stopProcessDemand()
        // Should be stopped cleanly
    }
}

