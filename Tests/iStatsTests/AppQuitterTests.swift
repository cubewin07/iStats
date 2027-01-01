import XCTest
@testable import iStats
@testable import iStatsCore

/// Only stand-ins are ever asked to quit here.
@MainActor
final class AppQuitterTests: XCTestCase {
    private final class FakeApp: QuittableApp {
        var bundleIdentifier: String? = "com.example.editor"
        var bundleURL: URL? = URL(fileURLWithPath: "/Applications/Editor.app")
        var isTerminated = false
        var accepts = true
        var quitsWhenAsked = true
        private(set) var requests: [String] = []

        func terminate() -> Bool {
            requests.append("quit")
            if accepts && quitsWhenAsked { isTerminated = true }
            return accepts
        }

        func forceTerminate() -> Bool {
            requests.append("force")
            if accepts { isTerminated = true }
            return accepts
        }
    }

    private final class FakeApps: QuittableApps {
        var app: FakeApp? = FakeApp()
        var startDate: Date?
        private(set) var lookups = 0

        init(startDate: Date?) { self.startDate = startDate }

        func app(pid: Int32) -> (any QuittableApp)? {
            lookups += 1
            return app
        }

        func startDate(of pid: Int32) async -> Date? { startDate }
    }

    private let started = Date(timeIntervalSince1970: 1_800_000_000.25)

    private func usage(
        bundleID: String? = "com.example.editor", path: String? = "/Applications/Editor.app",
        pid: Int32 = 500, startDate: Date?, owner: AppUsage.Owner = .user
    ) -> AppUsage {
        AppUsage(id: "editor", name: "Editor", bundleID: bundleID, appPath: path, mainPID: pid,
                 startDate: startDate, owner: owner, parts: [])
    }

    private func makeQuitter(_ apps: FakeApps, patience: Duration = .milliseconds(60)) -> AppQuitter {
        AppQuitter(apps: apps, ownPID: 42, patience: patience, checkInterval: .milliseconds(5))
    }

    private func quit(_ quitter: AppQuitter, _ app: AppUsage, force: Bool = false) async -> [AppQuitter.Report] {
        var reports: [AppQuitter.Report] = []
        if force {
            await quitter.forceQuit(app) { reports.append($0) }
        } else {
            await quitter.quit(app) { reports.append($0) }
        }
        return reports
    }

    func testAsksOnceAndSaysThatItHasQuit() async throws {
        let apps = FakeApps(startDate: started)
        let quitter = makeQuitter(apps)
        let reports = await quit(quitter, usage(startDate: started))
        XCTAssertEqual(reports, [.asked, .hasQuit])
        XCTAssertEqual(try XCTUnwrap(apps.app).requests, ["quit"])
        XCTAssertFalse(quitter.canForceQuit(usage(startDate: started)))
    }

    func testNoticesAnAppThatQuitsLater() async throws {
        let apps = FakeApps(startDate: started)
        let app = try XCTUnwrap(apps.app)
        app.quitsWhenAsked = false
        var reports: [AppQuitter.Report] = []
        await makeQuitter(apps, patience: .seconds(10)).quit(usage(startDate: started)) { report in
            reports.append(report)
            Task {
                try? await Task.sleep(for: .milliseconds(20))
                app.isTerminated = true
            }
        }
        XCTAssertEqual(reports, [.asked, .hasQuit])
    }

    func testSaysThatAnAppIsStillOpenAndStopsLooking() async throws {
        let apps = FakeApps(startDate: started)
        try XCTUnwrap(apps.app).quitsWhenAsked = false
        let before = ContinuousClock.now
        let reports = await quit(makeQuitter(apps), usage(startDate: started))
        XCTAssertEqual(reports, [.asked, .stillOpen])
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - before, .milliseconds(60))
        XCTAssertEqual(try XCTUnwrap(apps.app).requests, ["quit"], "it is asked once, not again and again")
    }

    func testAReusedProcessIDIsNeverQuit() async throws {
        let app = usage(startDate: started)
        // The same app, started again under the same process ID.
        for other in [started.addingTimeInterval(0.01), started.addingTimeInterval(3_600), nil] {
            let apps = FakeApps(startDate: other)
            let reports = await quit(makeQuitter(apps), app)
            XCTAssertEqual(reports, [.refused(.noLongerRunning)])
            XCTAssertEqual(try XCTUnwrap(apps.app).requests, [])
        }
        // Another app.
        let apps = FakeApps(startDate: started)
        try XCTUnwrap(apps.app).bundleIdentifier = "com.example.other"
        let reports = await quit(makeQuitter(apps), app)
        XCTAssertEqual(reports, [.refused(.noLongerRunning)])
        XCTAssertEqual(try XCTUnwrap(apps.app).requests, [])
    }

    func testAReusedProcessIDIsNeverForceQuitEither() async throws {
        let apps = FakeApps(startDate: started)
        let app = try XCTUnwrap(apps.app)
        app.quitsWhenAsked = false
        let quitter = makeQuitter(apps)
        _ = await quit(quitter, usage(startDate: started))
        let restarted = started.addingTimeInterval(60)
        apps.startDate = restarted

        let old = await quit(quitter, usage(startDate: started), force: true)
        XCTAssertEqual(old, [.refused(.noLongerRunning)])
        let new = await quit(quitter, usage(startDate: restarted), force: true)
        XCTAssertEqual(new, [.refused(.notAskedBefore)], "the restarted app was never asked")
        XCTAssertEqual(app.requests, ["quit"])
    }

    func testWithoutAStartDateNothingIsQuit() async throws {
        let apps = FakeApps(startDate: nil)
        let reports = await quit(makeQuitter(apps), usage(startDate: nil))
        XCTAssertEqual(reports, [.refused(.noLongerRunning)])
        XCTAssertEqual(try XCTUnwrap(apps.app).requests, [])
    }

    func testAnAppWithoutABundleIDIsRecognisedByItsPath() async throws {
        let apps = FakeApps(startDate: started)
        try XCTUnwrap(apps.app).bundleIdentifier = nil
        let moved = await quit(makeQuitter(apps), usage(bundleID: nil, path: "/Applications/Other.app", startDate: started))
        XCTAssertEqual(moved, [.refused(.noLongerRunning)])
        let same = await quit(makeQuitter(apps), usage(bundleID: nil, startDate: started))
        XCTAssertEqual(same, [.asked, .hasQuit])
    }

    func testIStatsFinderAndSystemProcessesAreNeverAsked() async throws {
        let cases: [(AppUsage, AppQuitPolicy.Refusal)] = [
            (usage(bundleID: AppQuitPolicy.ownBundleID, startDate: started), .iStats),
            (usage(pid: 42, startDate: started), .iStats),
            (usage(bundleID: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app", startDate: started), .finder),
            (usage(bundleID: "com.apple.dock", path: "/System/Library/CoreServices/Dock.app", startDate: started), .system),
            (usage(bundleID: nil, path: nil, startDate: started, owner: .system), .systemOrOtherAccount),
        ]
        for (app, reason) in cases {
            for force in [false, true] {
                let apps = FakeApps(startDate: started)
                let quitter = makeQuitter(apps)
                let reports = await quit(quitter, app, force: force)
                XCTAssertEqual(reports, [.refused(.notAllowed(reason))])
                XCTAssertEqual(apps.lookups, 0)
                XCTAssertFalse(quitter.canForceQuit(app))
            }
        }
    }

    func testForceQuitIsNeverTheFirstRequest() async throws {
        let apps = FakeApps(startDate: started)
        let app = try XCTUnwrap(apps.app)
        app.quitsWhenAsked = false
        let quitter = makeQuitter(apps)
        let editor = usage(startDate: started)

        XCTAssertFalse(quitter.canForceQuit(editor))
        let first = await quit(quitter, editor, force: true)
        XCTAssertEqual(first, [.refused(.notAskedBefore)])
        XCTAssertEqual(app.requests, [])

        _ = await quit(quitter, editor)
        XCTAssertTrue(quitter.canForceQuit(editor))
        let forced = await quit(quitter, editor, force: true)
        XCTAssertEqual(forced, [.asked, .hasQuit])
        XCTAssertEqual(app.requests, ["quit", "force"])
    }

    func testARequestThatWasNotSentDoesNotCountAsAsked() async throws {
        let apps = FakeApps(startDate: started)
        try XCTUnwrap(apps.app).accepts = false
        let quitter = makeQuitter(apps)
        let reports = await quit(quitter, usage(startDate: started))
        XCTAssertEqual(reports, [.refused(.notSent)])
        XCTAssertFalse(quitter.canForceQuit(usage(startDate: started)))
    }

    /// Reads this test process only.
    func testStartDateIsTheOneTheAppListHas() async throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let sampled = await Task.detached { () -> Date? in
            let sample = ProcessSampler().sample(appMap: [:])
            return sample.apps.flatMap(\.parts).first { $0.pid == pid }?.startDate
        }.value
        let read = await MacQuittableApps().startDate(of: pid)
        XCTAssertNotNil(read)
        XCTAssertEqual(read, try XCTUnwrap(sampled))
    }

    func testSentencesNameTheApp() {
        XCTAssertEqual(AppQuitter.Report.asked.sentence(appName: "Xcode"), "Asked Xcode to quit")
        XCTAssertEqual(AppQuitter.Report.stillOpen.sentence(appName: "Xcode"), "Xcode is still open")
        XCTAssertEqual(AppQuitter.Report.refused(.notAllowed(.finder)).sentence(appName: "Finder"),
                       AppQuitPolicy.Refusal.finder.sentence)
    }
}
