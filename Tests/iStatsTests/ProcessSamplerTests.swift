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

    func testThisProcessIsListedWithItsStartAndAsTheUsers() throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let sampler = ProcessSampler()
        _ = sampler.sample(appMap: [:])
        usleep(100_000)
        let sample = sampler.sample(appMap: [:])

        let app = try XCTUnwrap(sample.apps.first { $0.parts.contains { $0.pid == pid } })
        let part = try XCTUnwrap(app.parts.first { $0.pid == pid })
        let start = try XCTUnwrap(part.startDate)
        XCTAssertLessThan(start, Date())
        XCTAssertGreaterThan(start, Date(timeIntervalSinceNow: -3600), "Tests do not run for an hour")
        XCTAssertNotNil(app.startDate)
        XCTAssertEqual(app.owner, .user)
        XCTAssertFalse(part.name.isEmpty)

        XCTAssertEqual(Set(sample.apps.map(\.id)).count, sample.apps.count, "Ids are unique")
        XCTAssertGreaterThan(sample.apps.count, 5)
    }

    /// App lists refresh every 2 s while a panel that shows one is open.
    func testAppListsCostLittleWhileAPanelIsOpen() {
        let sampler = ProcessSampler()
        _ = sampler.sample(appMap: [:])

        func threadCPUSeconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
        let passes = 10
        let start = threadCPUSeconds()
        for _ in 0..<passes {
            usleep(50_000)
            _ = sampler.sample(appMap: [:])
        }
        let perPass = (threadCPUSeconds() - start) / Double(passes)
        let percent = perPass / 2.0 * 100
        print(String(format: "App lists: %.1f ms per pass, %.3f%% average CPU", perPass * 1000, percent))
        XCTAssertLessThan(percent, 1.5)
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

