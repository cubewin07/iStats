import Combine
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


/// One loop reads apps, at two speeds (Task 10.5).
@MainActor
final class AppReadingLoopTests: XCTestCase {

    /// Stands in for the real reading and notices two at once.
    private final class Reader: @unchecked Sendable {
        private let lock = NSLock()
        private var running = 0
        private var _count = 0
        private var _mostAtOnce = 0
        let duration: TimeInterval

        init(duration: TimeInterval = 0) { self.duration = duration }

        var count: Int { lock.withLock { _count } }
        var mostAtOnce: Int { lock.withLock { _mostAtOnce } }

        func read() -> ProcessSample {
            lock.withLock { running += 1; _count += 1; _mostAtOnce = max(_mostAtOnce, running) }
            if duration > 0 { Thread.sleep(forTimeInterval: duration) }
            lock.withLock { running -= 1 }
            let item = ProcessInfoItem(pid: 7, name: "SecretApp", cpuPercent: 12, memoryBytes: 1024)
            let app = AppUsage(id: "secret.app", name: "SecretApp", mainPID: 7, parts: [.init(pid: 7, name: "SecretApp", cpuPercent: 12)])
            return ProcessSample(topCPU: [item], topMemory: [item], apps: [app])
        }
    }

    private var suiteName = ""
    private var coordinator: MetricsCoordinator!

    /// A coordinator whose `isRunning` is on but whose other samplers are off.
    private func makeCoordinator(_ reader: Reader, open: TimeInterval = 0.05, background: TimeInterval = 30) -> MetricsCoordinator {
        suiteName = "test.istats.appreading.\(UUID().uuidString)"
        let preferences = PreferencesStore(userDefaults: UserDefaults(suiteName: suiteName)!)
        preferences.enabledCategories = []
        let coordinator = MetricsCoordinator(preferencesStore: preferences, lowPowerModeProvider: { false })
        coordinator.processReaderForTesting = { reader.read() }
        coordinator.processIntervals = (panelOpen: open, background: background)
        self.coordinator = coordinator
        return coordinator
    }

    override func tearDown() async throws {
        coordinator?.stop()
        coordinator = nil
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private func wait(_ seconds: TimeInterval) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { await wait(0.01) }
        XCTAssertTrue(condition())
    }

    func testIntervalsFollowTheDecision() {
        XCTAssertEqual(MetricsCoordinator.defaultProcessIntervals.panelOpen, 2)
        XCTAssertEqual(MetricsCoordinator.defaultProcessIntervals.background, 30)
    }

    func testAPanelChangesTheSpeedWithoutASecondLoop() async {
        let reader = Reader(duration: 0.02)
        let coordinator = makeCoordinator(reader)
        coordinator.start()
        await waitUntil { reader.count == 1 }
        await wait(0.3)
        XCTAssertEqual(reader.count, 1, "Slow while closed")

        coordinator.startProcessDemand()
        await waitUntil { reader.count >= 4 }
        for _ in 0..<20 {
            coordinator.stopProcessDemand()
            coordinator.startProcessDemand()
            await wait(0.005)
        }
        coordinator.stopProcessDemand()
        await wait(0.1)
        let afterClosing = reader.count
        await wait(0.3)
        XCTAssertEqual(reader.count, afterClosing, "Slow again after closing")
        XCTAssertEqual(reader.mostAtOnce, 1)
    }

    func testPauseAndResumeNeverReadTwiceAtOnce() async {
        let reader = Reader(duration: 0.05)
        let coordinator = makeCoordinator(reader)
        coordinator.start()
        coordinator.startProcessDemand()
        for _ in 0..<10 {
            coordinator.pauseSampling()
            coordinator.resumeSampling()
            await wait(0.01)
        }
        await waitUntil { reader.count >= 3 }
        XCTAssertEqual(reader.mostAtOnce, 1)

        coordinator.pauseSampling()
        await wait(0.1)
        let whenPaused = reader.count
        let shown = coordinator.latestProcesses
        await wait(0.3)
        XCTAssertEqual(reader.count, whenPaused, "Nothing is read while paused, even with a panel open")
        XCTAssertEqual(coordinator.latestProcesses, shown)

        coordinator.resumeSampling()
        await waitUntil { reader.count > whenPaused }
        coordinator.stopProcessDemand()
    }

    func testClosedPanelsRecordHistoryWithoutPublishing() async {
        let reader = Reader()
        let coordinator = makeCoordinator(reader, background: 0.05)
        coordinator.start()
        var changes = 0
        let observer = coordinator.objectWillChange.sink { changes += 1 }
        defer { observer.cancel() }

        await waitUntil { coordinator.appHistory["secret.app"] != nil && reader.count >= 4 }
        XCTAssertEqual(changes, 0)
        XCTAssertNil(coordinator.latestProcesses)

        coordinator.startProcessDemand()
        XCTAssertNotNil(coordinator.latestProcesses, "A panel starts with the last background reading")
        XCTAssertGreaterThan(coordinator.appHistory["secret.app"]?.recentPoints().count ?? 0, 1, "And with history")
        coordinator.stopProcessDemand()
    }

    /// A gap over twice the background interval, as after sleep: the reading only sets the starting point.
    func testTheReadingAfterALongGapIsNotRecorded() async {
        let reader = Reader()
        let coordinator = makeCoordinator(reader, open: 0.5, background: 0.1)
        coordinator.startProcessDemand()
        await waitUntil { reader.count >= 3 }
        XCTAssertTrue(coordinator.appHistory.apps.isEmpty)
        coordinator.stopProcessDemand()
    }

    func testReadsSlowlyWhileTheDisplaySleepsEvenWithAPanelOpen() async {
        let reader = Reader()
        let coordinator = makeCoordinator(reader)
        coordinator.setUnattended(.displayAsleep, active: true)
        coordinator.startProcessDemand()
        await waitUntil { reader.count == 1 }
        await wait(0.3)
        XCTAssertEqual(reader.count, 1)
        coordinator.setUnattended(.displayAsleep, active: false)
        await waitUntil { reader.count >= 3 }
        coordinator.stopProcessDemand()
    }

    func testAnUnusedCoordinatorIsReleased() async {
        let reader = Reader()
        weak var released = makeCoordinator(reader)
        coordinator.startProcessDemand()
        await waitUntil { reader.count >= 2 }
        coordinator = nil
        await waitUntil { released == nil }
    }

    func testNoAppNameInTheDiagnosticsReport() async {
        let reader = Reader()
        let coordinator = makeCoordinator(reader, background: 0.05)
        coordinator.start()
        await waitUntil { coordinator.appHistory["secret.app"] != nil }
        let report = DiagnosticsReport.current(availability: coordinator.categoryAvailability).render()
        XCTAssertFalse(report.contains("SecretApp"))
        XCTAssertFalse(report.contains("secret.app"))
    }
}
