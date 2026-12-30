import CryptoKit
import Foundation
import SwiftUI
import XCTest
@testable import iStats
@testable import iStatsCore

@MainActor
final class UpdateManagerTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var preferencesStore: PreferencesStore!
    private var tempRoot: URL!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "test.istats.updatemanager.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        preferencesStore = PreferencesStore(userDefaults: defaults)
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("iStatsUpdateManagerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try await super.tearDown()
    }

    // MARK: - Helpers

    private func makeRelease(tag: String = "v0.2.0", size: Int64 = 1024) -> GitHubRelease {
        GitHubRelease(
            tagName: tag,
            name: "iStats \(tag)",
            body: "Release notes for \(tag)",
            htmlURL: URL(string: "https://github.com/cubewin07/iStats/releases/tag/\(tag)")!,
            isDraft: false,
            isPrerelease: false,
            publishedAt: "2026-12-14T00:00:00Z",
            assets: [
                GitHubReleaseAsset(
                    name: "iStats-\(tag).zip",
                    browserDownloadURL: URL(string: "https://github.com/cubewin07/iStats/releases/download/\(tag)/iStats-\(tag).zip")!,
                    size: size
                ),
                GitHubReleaseAsset(
                    name: "iStats-\(tag).zip.sha256",
                    browserDownloadURL: URL(string: "https://github.com/cubewin07/iStats/releases/download/\(tag)/iStats-\(tag).zip.sha256")!,
                    size: 84
                ),
                GitHubReleaseAsset(
                    name: "iStats-\(tag).zip.sig",
                    browserDownloadURL: URL(string: "https://github.com/cubewin07/iStats/releases/download/\(tag)/iStats-\(tag).zip.sig")!,
                    size: 90
                )
            ]
        )
    }

    private func makeUpdate(tag: String = "v0.2.0", size: Int64 = 1024) -> AvailableUpdate {
        let release = makeRelease(tag: tag, size: size)
        guard case .available(let update) = UpdateCheckPolicy.evaluateUpdate(
            current: AppVersion(major: 0, minor: 1, patch: 0),
            release: release,
            skippedVersion: nil,
            includeSkipped: true
        ) else {
            fatalError("Expected valid AvailableUpdate")
        }
        return update
    }

    // MARK: - Feed & State Machine Tests

    func testCheckForUpdatesStoresETagAndHandles304WithCachedNewerRelease() async {
        let release = makeRelease(tag: "v0.2.0")
        let fetcher = MockFeedFetcher(results: [
            .updated(release, etag: "\"etag-v020\""),
            .notModified
        ])
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)

        let manager = UpdateManager(
            preferencesStore: preferencesStore,
            currentVersionProvider: { AppVersion(major: 0, minor: 1, patch: 0, build: 1) },
            targetAppURLProvider: { self.tempRoot.appendingPathComponent("iStats.app") },
            feedFetcher: fetcher,
            downloader: MockDownloader(),
            verifier: MockVerifier(stagedURL: tempRoot.appendingPathComponent("Staged/iStats.app")),
            installer: MockInstaller(writable: true),
            nowProvider: { fixedNow },
            stagingRoot: tempRoot
        )

        // 1. Initial check gets 200 -> .available and caches ETag + release JSON.
        await manager.checkForUpdates(isAutomatic: false)
        guard case .available(let firstAvailable) = manager.state else {
            return XCTFail("Expected .available, got \(manager.state)")
        }
        XCTAssertEqual(firstAvailable.version, AppVersion(major: 0, minor: 2, patch: 0))
        XCTAssertEqual(preferencesStore.lastUpdateETag, "\"etag-v020\"")
        XCTAssertNotNil(preferencesStore.lastCachedReleaseData)

        // 2. Second check returns 304 -> must re-evaluate cached release and STAY .available (not falsely up to date!).
        await manager.checkForUpdates(isAutomatic: false)
        guard case .available(let secondAvailable) = manager.state else {
            return XCTFail("Expected .available on 304 with pending update, got \(manager.state)")
        }
        XCTAssertEqual(secondAvailable.version, AppVersion(major: 0, minor: 2, patch: 0))
        XCTAssertEqual(fetcher.receivedETags, [nil, "\"etag-v020\""])
    }

    func test304WithUpToDateCachedReleaseReportsUpToDate() async {
        let release = makeRelease(tag: "v0.1.0")
        let fetcher = MockFeedFetcher(results: [
            .updated(release, etag: "\"etag-v010\""),
            .notModified
        ])
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)

        let manager = UpdateManager(
            preferencesStore: preferencesStore,
            currentVersionProvider: { AppVersion(major: 0, minor: 1, patch: 0) },
            targetAppURLProvider: { self.tempRoot.appendingPathComponent("iStats.app") },
            feedFetcher: fetcher,
            downloader: MockDownloader(),
            verifier: MockVerifier(stagedURL: tempRoot),
            installer: MockInstaller(writable: true),
            nowProvider: { fixedNow },
            stagingRoot: tempRoot
        )

        await manager.checkForUpdates(isAutomatic: false)
        XCTAssertEqual(manager.state, .upToDate(checkedAt: fixedNow))

        await manager.checkForUpdates(isAutomatic: false)
        XCTAssertEqual(manager.state, .upToDate(checkedAt: fixedNow))
    }

    func testSkipVersionHidesAutomaticCheckButSurfacesManualCheck() async {
        let release = makeRelease(tag: "v0.2.0")
        let fetcher = MockFeedFetcher(results: [
            .updated(release, etag: nil),
            .updated(release, etag: nil),
            .updated(release, etag: nil)
        ])
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)

        let manager = UpdateManager(
            preferencesStore: preferencesStore,
            currentVersionProvider: { AppVersion(major: 0, minor: 1, patch: 0) },
            targetAppURLProvider: { self.tempRoot.appendingPathComponent("iStats.app") },
            feedFetcher: fetcher,
            downloader: MockDownloader(),
            verifier: MockVerifier(stagedURL: tempRoot),
            installer: MockInstaller(writable: true),
            nowProvider: { fixedNow },
            stagingRoot: tempRoot
        )

        await manager.checkForUpdates(isAutomatic: false)
        guard case .available(let update) = manager.state else {
            return XCTFail("Expected available update")
        }

        manager.skipVersion(update.version)
        XCTAssertEqual(preferencesStore.skippedUpdateVersion, "0.2.0")
        XCTAssertEqual(manager.state, .upToDate(checkedAt: fixedNow))

        await manager.checkForUpdates(isAutomatic: true)
        XCTAssertEqual(manager.state, .upToDate(checkedAt: fixedNow))

        await manager.checkForUpdates(isAutomatic: false)
        guard case .available(let manual) = manager.state else {
            return XCTFail("Manual check should still surface skipped release")
        }
        XCTAssertEqual(manual.version, AppVersion(major: 0, minor: 2, patch: 0))
    }

    func testBackgroundCheckRespectsThrottleAndToggle() async throws {
        let release = makeRelease(tag: "v0.2.0")
        let fetcher = MockFeedFetcher(results: [.updated(release, etag: nil)])
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        preferencesStore.lastUpdateCheckDate = now.addingTimeInterval(-3600) // 1 hour ago (< 24h)
        let manager = UpdateManager(
            preferencesStore: preferencesStore,
            currentVersionProvider: { AppVersion(major: 0, minor: 1, patch: 0) },
            targetAppURLProvider: { self.tempRoot.appendingPathComponent("iStats.app") },
            feedFetcher: fetcher,
            downloader: MockDownloader(),
            verifier: MockVerifier(stagedURL: tempRoot),
            installer: MockInstaller(writable: true),
            nowProvider: { now },
            stagingRoot: tempRoot
        )

        manager.checkForUpdatesInBackgroundIfDue()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(fetcher.receivedETags.isEmpty, "Should not fetch within 24h throttle")

        preferencesStore.automaticallyChecksForUpdates = false
        preferencesStore.lastUpdateCheckDate = nil
        manager.checkForUpdatesInBackgroundIfDue()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(fetcher.receivedETags.isEmpty, "Should not fetch when auto-check is disabled")
    }

    private func makeManager(_ results: [FeedFetchResult], current: AppVersion = AppVersion(major: 0, minor: 1, patch: 0)) -> UpdateManager {
        UpdateManager(
            preferencesStore: preferencesStore,
            currentVersionProvider: { current },
            targetAppURLProvider: { self.tempRoot.appendingPathComponent("iStats.app") },
            feedFetcher: MockFeedFetcher(results: results),
            downloader: MockDownloader(),
            verifier: MockVerifier(stagedURL: tempRoot.appendingPathComponent("Staged/iStats.app")),
            installer: MockInstaller(writable: true),
            nowProvider: { Date(timeIntervalSince1970: 1_700_000_000) },
            stagingRoot: tempRoot
        )
    }

    func testAutomaticCheckAnnouncesEachVersionOnce() async {
        let manager = makeManager([
            .updated(makeRelease(tag: "v0.2.0"), etag: "a"),
            .updated(makeRelease(tag: "v0.2.0"), etag: "a"),
            .updated(makeRelease(tag: "v0.3.0"), etag: "b")
        ])
        var announced: [String] = []
        manager.onUpdateFound = { announced.append($0.tagName) }
        for _ in 0..<3 { await manager.checkForUpdates(isAutomatic: true) }
        XCTAssertEqual(announced, ["v0.2.0", "v0.3.0"])
        XCTAssertEqual(manager.pendingUpdate?.tagName, "v0.3.0")
    }

    func testPanelHeaderMarksAPendingUpdate() async throws {
        func image(_ manager: UpdateManager) throws -> Data {
            let strip = PanelHeaderStrip(
                destination: .overview, enabledCategories: Set(MetricCategory.allCases), hasBattery: true,
                isPinned: false, isPaused: false, onSelectDestination: { _ in }, onTogglePin: {}, onClose: {},
                onOpenSettings: {}, onQuit: {}, updateManager: manager
            )
            let host = NSHostingView(rootView: strip.padding(12).frame(width: Instrument.Size.panelWidth)
                .background(Color(nsColor: .windowBackgroundColor)))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        }
        let manager = makeManager([.updated(makeRelease(), etag: "a")])
        let before = try image(manager)
        await manager.checkForUpdates(isAutomatic: true)
        let after = try image(manager)
        if let folder = ProcessInfo.processInfo.environment["ISTATS_RENDER_DIR"] {
            try after.write(to: URL(fileURLWithPath: folder).appendingPathComponent("update-dot.png"))
        }
        XCTAssertNotEqual(before, after)
    }

    func testAutomaticCheckKeepsADownloadedUpdate() async {
        let manager = makeManager([.updated(makeRelease(tag: "v0.3.0"), etag: "b")])
        await manager.downloadAndStage(makeUpdate())
        guard case .readyToInstall = manager.state else { return XCTFail("Expected .readyToInstall, got \(manager.state)") }
        await manager.checkForUpdates(isAutomatic: true)
        XCTAssertEqual(manager.pendingUpdate?.tagName, "v0.2.0", "The download must survive a background check")
        guard case .readyToInstall = manager.state else { return XCTFail("Expected .readyToInstall, got \(manager.state)") }
    }

    func testFailedAutomaticCheckKeepsAKnownUpdate() async {
        // An empty 304 with no cached release makes the check fail.
        let manager = makeManager([.updated(makeRelease(tag: "v0.2.0"), etag: "a"), .notModified, .notModified])
        await manager.checkForUpdates(isAutomatic: true)
        preferencesStore.lastCachedReleaseData = nil
        await manager.checkForUpdates(isAutomatic: true)
        XCTAssertEqual(manager.pendingUpdate?.tagName, "v0.2.0")
    }

    func testInstallTransitionsToNeedsManualInstallWhenNotWritable() async {
        let stagedApp = tempRoot.appendingPathComponent("Staged/iStats.app", isDirectory: true)
        let downloader = MockDownloader(artifacts: DownloadedUpdateArtifacts(
            archiveURL: tempRoot.appendingPathComponent("dummy.zip"),
            checksumText: "",
            signatureText: "",
            stagingDirectory: tempRoot.appendingPathComponent("StagingRun", isDirectory: true)
        ))
        let installer = MockInstaller(writable: false)

        let manager = UpdateManager(
            preferencesStore: preferencesStore,
            currentVersionProvider: { AppVersion(major: 0, minor: 1, patch: 0) },
            targetAppURLProvider: { URL(fileURLWithPath: "/Applications/iStats.app") },
            feedFetcher: MockFeedFetcher(results: []),
            downloader: downloader,
            verifier: MockVerifier(stagedURL: stagedApp),
            installer: installer,
            stagingRoot: tempRoot
        )

        await manager.downloadAndStage(makeUpdate())
        XCTAssertEqual(manager.state, .readyToInstall(makeUpdate(), stagedAppURL: stagedApp))

        await manager.installStagedUpdate()
        XCTAssertEqual(manager.state, .needsManualInstall(stagedAppURL: stagedApp))
        XCTAssertFalse(installer.didLaunchHelper)
    }

    func testInstallLaunchesHelperWhenWritable() async {
        let stagedApp = tempRoot.appendingPathComponent("Staged/iStats.app", isDirectory: true)
        let stagingDir = tempRoot.appendingPathComponent("StagingRun", isDirectory: true)
        let downloader = MockDownloader(artifacts: DownloadedUpdateArtifacts(
            archiveURL: tempRoot.appendingPathComponent("dummy.zip"),
            checksumText: "",
            signatureText: "",
            stagingDirectory: stagingDir
        ))
        let installer = MockInstaller(writable: true)

        let manager = UpdateManager(
            preferencesStore: preferencesStore,
            currentVersionProvider: { AppVersion(major: 0, minor: 1, patch: 0) },
            targetAppURLProvider: { self.tempRoot.appendingPathComponent("iStats.app") },
            feedFetcher: MockFeedFetcher(results: []),
            downloader: downloader,
            verifier: MockVerifier(stagedURL: stagedApp),
            installer: installer,
            stagingRoot: tempRoot
        )

        await manager.downloadAndStage(makeUpdate())
        await manager.installStagedUpdate()
        XCTAssertTrue(installer.didLaunchHelper)
        XCTAssertEqual(installer.lastStagedURL, stagedApp)
        XCTAssertEqual(installer.lastStagingDir, stagingDir)
    }

    func testConcurrentInstallRequestsLaunchHelperOnce() async {
        let installer = MockInstaller(writable: true, launchDelay: .milliseconds(100))
        let manager = UpdateManager(
            preferencesStore: preferencesStore,
            currentVersionProvider: { AppVersion(major: 0, minor: 1, patch: 0) },
            targetAppURLProvider: { self.tempRoot.appendingPathComponent("iStats.app") },
            feedFetcher: MockFeedFetcher(results: []),
            downloader: MockDownloader(artifacts: DownloadedUpdateArtifacts(
                archiveURL: tempRoot.appendingPathComponent("dummy.zip"),
                checksumText: "",
                signatureText: "",
                stagingDirectory: tempRoot.appendingPathComponent("StagingRun", isDirectory: true)
            )),
            verifier: MockVerifier(stagedURL: tempRoot.appendingPathComponent("Staged/iStats.app")),
            installer: installer,
            stagingRoot: tempRoot
        )

        await manager.downloadAndStage(makeUpdate())
        let first = Task { await manager.installStagedUpdate() }
        let second = Task { await manager.installStagedUpdate() }
        await first.value
        await second.value
        XCTAssertEqual(installer.launchCount, 1)
    }

    // MARK: - DefaultUpdateVerifier Crypto & Ditto Tests

    func testDefaultUpdateVerifierEndToEndAndTamperRejection() async throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let publicKeyBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()

        let sourceDir = tempRoot.appendingPathComponent("BuildProduct", isDirectory: true)
        let appDir = sourceDir.appendingPathComponent("iStats.app", isDirectory: true)
        let contentsDir = appDir.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsDir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "CFBundleIdentifier": "com.istats.iStats",
            "CFBundleShortVersionString": "0.2.0",
            "CFBundleVersion": "2",
            "LSMinimumSystemVersion": "13.0"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"))

        let stagingDir = tempRoot.appendingPathComponent("VerifierStaging", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let zipURL = stagingDir.appendingPathComponent("iStats-v0.2.0.zip")

        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", appDir.path, zipURL.path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)

        let zipData = try Data(contentsOf: zipURL)
        let digest = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
        let checksumText = "\(digest)  iStats-v0.2.0.zip\n"
        let signature = try privateKey.signature(for: zipData)
        let signatureText = signature.base64EncodedString() + "\n"

        let update = makeUpdate(tag: "v0.2.0", size: Int64(zipData.count))
        let artifacts = DownloadedUpdateArtifacts(
            archiveURL: zipURL,
            checksumText: checksumText,
            signatureText: signatureText,
            stagingDirectory: stagingDir
        )

        let verifier = DefaultUpdateVerifier(
            publicKeyBase64: publicKeyBase64,
            currentOSVersion: OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0),
            runCodesignCheck: false
        )

        // Valid archive passes all checks and returns extracted iStats.app.
        let extractedApp = try await verifier.verifyAndStage(artifacts: artifacts, expectedUpdate: update)
        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedApp.appendingPathComponent("Contents/Info.plist").path))

        // Bad SHA-256 fails.
        let badChecksumArtifacts = DownloadedUpdateArtifacts(
            archiveURL: zipURL,
            checksumText: String(repeating: "0", count: 64) + "  iStats-v0.2.0.zip\n",
            signatureText: signatureText,
            stagingDirectory: stagingDir
        )
        do {
            _ = try await verifier.verifyAndStage(artifacts: badChecksumArtifacts, expectedUpdate: update)
            XCTFail("Expected checksumMismatch")
        } catch let error as UpdateError {
            XCTAssertEqual(error, .checksumMismatch)
        }

        // Wrong Ed25519 signature fails.
        let otherKey = Curve25519.Signing.PrivateKey()
        let wrongSig = try otherKey.signature(for: zipData).base64EncodedString()
        let badSigArtifacts = DownloadedUpdateArtifacts(
            archiveURL: zipURL,
            checksumText: checksumText,
            signatureText: wrongSig,
            stagingDirectory: stagingDir
        )
        do {
            _ = try await verifier.verifyAndStage(artifacts: badSigArtifacts, expectedUpdate: update)
            XCTFail("Expected invalidSignature")
        } catch let error as UpdateError {
            XCTAssertEqual(error, .invalidSignature)
        }

        // Missing public key fails.
        let noKeyVerifier = DefaultUpdateVerifier(publicKeyBase64: "", runCodesignCheck: false)
        do {
            _ = try await noKeyVerifier.verifyAndStage(artifacts: artifacts, expectedUpdate: update)
            XCTFail("Expected missingPublicKey")
        } catch let error as UpdateError {
            XCTAssertEqual(error, .missingPublicKey)
        }

        // Incompatible macOS requirement fails.
        let oldOSVerifier = DefaultUpdateVerifier(
            publicKeyBase64: publicKeyBase64,
            currentOSVersion: OperatingSystemVersion(majorVersion: 12, minorVersion: 0, patchVersion: 0),
            runCodesignCheck: false
        )
        do {
            _ = try await oldOSVerifier.verifyAndStage(artifacts: artifacts, expectedUpdate: update)
            XCTFail("Expected unsupportedOSVersion")
        } catch let error as UpdateError {
            XCTAssertEqual(error, .unsupportedOSVersion(required: "13.0"))
        }
    }

    func testDefaultUpdateInstallerCopiesHelperToStagingBeforeLaunch() async throws {
        let stagingDir = tempRoot.appendingPathComponent("InstallerStaging", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let stagedApp = stagingDir.appendingPathComponent("iStats.app", isDirectory: true)
        let targetApp = tempRoot.appendingPathComponent("iStats.app", isDirectory: true)

        var didTerminate = false
        let installer = DefaultUpdateInstaller(
            helperSourceURLProvider: { URL(fileURLWithPath: "/usr/bin/true") },
            terminateHandler: { didTerminate = true }
        )

        XCTAssertTrue(installer.isTargetWritable(targetAppURL: targetApp))
        try await installer.launchHelperAndTerminate(
            stagedAppURL: stagedApp,
            targetAppURL: targetApp,
            stagingDirectory: stagingDir
        )

        XCTAssertTrue(didTerminate)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagingDir.appendingPathComponent("iStatsUpdater").path))
    }
}

// MARK: - Mocks

private final class MockFeedFetcher: ReleaseFeedFetching, @unchecked Sendable {
    private var results: [FeedFetchResult]
    private(set) var receivedETags: [String?] = []

    init(results: [FeedFetchResult]) {
        self.results = results
    }

    func fetchLatestRelease(etag: String?) async throws -> FeedFetchResult {
        receivedETags.append(etag)
        guard !results.isEmpty else {
            return .notModified
        }
        return results.removeFirst()
    }
}

private struct MockDownloader: ArchiveDownloading {
    let artifacts: DownloadedUpdateArtifacts

    init(artifacts: DownloadedUpdateArtifacts = DownloadedUpdateArtifacts(
        archiveURL: URL(fileURLWithPath: "/tmp/dummy.zip"),
        checksumText: "",
        signatureText: "",
        stagingDirectory: URL(fileURLWithPath: "/tmp")
    )) {
        self.artifacts = artifacts
    }

    func download(
        assets: SelectedReleaseAssets,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> DownloadedUpdateArtifacts {
        progress(0.5)
        progress(1.0)
        return artifacts
    }
}

private struct MockVerifier: UpdateVerifyingAndStaging {
    let stagedURL: URL

    func verifyAndStage(
        artifacts: DownloadedUpdateArtifacts,
        expectedUpdate: AvailableUpdate
    ) async throws -> URL {
        stagedURL
    }
}

private final class MockInstaller: UpdateInstalling, @unchecked Sendable {
    let writable: Bool
    let launchDelay: Duration
    private(set) var launchCount = 0
    var didLaunchHelper: Bool { launchCount > 0 }
    private(set) var lastStagedURL: URL?
    private(set) var lastStagingDir: URL?

    init(writable: Bool, launchDelay: Duration = .zero) {
        self.writable = writable
        self.launchDelay = launchDelay
    }

    func isTargetWritable(targetAppURL: URL) -> Bool {
        writable
    }

    func launchHelperAndTerminate(
        stagedAppURL: URL,
        targetAppURL: URL,
        stagingDirectory: URL
    ) async throws {
        launchCount += 1
        try await Task.sleep(for: launchDelay)
        lastStagedURL = stagedAppURL
        lastStagingDir = stagingDirectory
    }
}
