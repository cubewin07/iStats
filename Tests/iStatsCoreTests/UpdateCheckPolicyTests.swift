import XCTest
@testable import iStatsCore

final class UpdateCheckPolicyTests: XCTestCase {
    private func makeRelease(tag: String = "v0.2.0") -> GitHubRelease {
        GitHubRelease(
            tagName: tag,
            name: "Release \(tag)",
            body: "Changelog",
            htmlURL: URL(string: "https://github.com/cubewin07/iStats/releases/tag/\(tag)")!,
            isDraft: false,
            isPrerelease: false,
            publishedAt: "2026-12-14T00:00:00Z",
            assets: [
                GitHubReleaseAsset(
                    name: "iStats-\(tag).zip",
                    browserDownloadURL: URL(string: "https://github.com/cubewin07/iStats/releases/download/\(tag)/iStats-\(tag).zip")!,
                    size: 100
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

    func testEvaluateUpdateAvailabilityAndSkippedBehavior() {
        let current = AppVersion(major: 0, minor: 1, patch: 0, build: 1)
        let newer = makeRelease(tag: "v0.2.0")
        let same = makeRelease(tag: "v0.1.0")
        let older = makeRelease(tag: "v0.0.9")

        if case .available(let update) = UpdateCheckPolicy.evaluateUpdate(
            current: current,
            release: newer,
            skippedVersion: nil,
            includeSkipped: false
        ) {
            XCTAssertEqual(update.version, AppVersion(major: 0, minor: 2, patch: 0))
            XCTAssertEqual(update.tagName, "v0.2.0")
        } else {
            XCTFail("Expected available update")
        }

        XCTAssertEqual(
            UpdateCheckPolicy.evaluateUpdate(current: current, release: same, skippedVersion: nil, includeSkipped: true),
            .upToDate
        )
        XCTAssertEqual(
            UpdateCheckPolicy.evaluateUpdate(current: current, release: older, skippedVersion: nil, includeSkipped: true),
            .upToDate
        )

        XCTAssertEqual(
            UpdateCheckPolicy.evaluateUpdate(current: current, release: newer, skippedVersion: "0.2.0", includeSkipped: false),
            .skipped(AppVersion(major: 0, minor: 2, patch: 0))
        )

        if case .available(let manual) = UpdateCheckPolicy.evaluateUpdate(
            current: current,
            release: newer,
            skippedVersion: "0.2.0",
            includeSkipped: true
        ) {
            XCTAssertEqual(manual.version, AppVersion(major: 0, minor: 2, patch: 0))
        } else {
            XCTFail("Manual check with includeSkipped=true should surface skipped release")
        }
    }

    func testAutomaticCheckThrottleBoundaries() {
        let now = Date(timeIntervalSince1970: 1_000_000)

        XCTAssertFalse(UpdateCheckPolicy.shouldPerformAutomaticCheck(isEnabled: false, now: now, lastCheckDate: nil))
        XCTAssertTrue(UpdateCheckPolicy.shouldPerformAutomaticCheck(isEnabled: true, now: now, lastCheckDate: nil))

        let justUnder24h = now.addingTimeInterval(-(86_400 - 1))
        XCTAssertFalse(UpdateCheckPolicy.shouldPerformAutomaticCheck(isEnabled: true, now: now, lastCheckDate: justUnder24h))

        let exactly24h = now.addingTimeInterval(-86_400)
        XCTAssertTrue(UpdateCheckPolicy.shouldPerformAutomaticCheck(isEnabled: true, now: now, lastCheckDate: exactly24h))

        let over24h = now.addingTimeInterval(-90_000)
        XCTAssertTrue(UpdateCheckPolicy.shouldPerformAutomaticCheck(isEnabled: true, now: now, lastCheckDate: over24h))

        let inFuture = now.addingTimeInterval(86_400 * 30)
        XCTAssertTrue(UpdateCheckPolicy.shouldPerformAutomaticCheck(isEnabled: true, now: now, lastCheckDate: inFuture))
    }

    func testOSVersionCompatibilityCheck() {
        let macOS13 = OperatingSystemVersion(majorVersion: 13, minorVersion: 5, patchVersion: 1)
        let macOS14 = OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)

        XCTAssertTrue(UpdateCheckPolicy.isOSVersionSupported(minimumSystemVersion: "13.0", current: macOS13))
        XCTAssertTrue(UpdateCheckPolicy.isOSVersionSupported(minimumSystemVersion: "13.5.1", current: macOS13))
        XCTAssertFalse(UpdateCheckPolicy.isOSVersionSupported(minimumSystemVersion: "13.5.2", current: macOS13))
        XCTAssertFalse(UpdateCheckPolicy.isOSVersionSupported(minimumSystemVersion: "14.0", current: macOS13))
        XCTAssertTrue(UpdateCheckPolicy.isOSVersionSupported(minimumSystemVersion: "14.0", current: macOS14))
        XCTAssertFalse(UpdateCheckPolicy.isOSVersionSupported(minimumSystemVersion: "", current: macOS14))
        XCTAssertFalse(UpdateCheckPolicy.isOSVersionSupported(minimumSystemVersion: "14.beta", current: macOS14))
    }
}
