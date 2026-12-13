import XCTest
@testable import iStatsCore

final class AppVersionTests: XCTestCase {
    func testParsesValidVersionFormats() {
        let v1 = AppVersion(parsing: "0.2.0")
        XCTAssertEqual(v1, AppVersion(major: 0, minor: 2, patch: 0))

        let v2 = AppVersion(parsing: "v1.10.3")
        XCTAssertEqual(v2, AppVersion(major: 1, minor: 10, patch: 3))

        let v3 = AppVersion(parsing: "  V2.4  \n")
        XCTAssertEqual(v3, AppVersion(major: 2, minor: 4, patch: 0))

        let v4 = AppVersion(parsing: "1.0.0-beta.1")
        XCTAssertEqual(v4, AppVersion(major: 1, minor: 0, patch: 0, prerelease: "beta.1"))

        let v5 = AppVersion(parsing: "0.1.0+42")
        XCTAssertEqual(v5, AppVersion(major: 0, minor: 1, patch: 0, build: 42))
    }

    func testRejectsInvalidVersions() {
        let invalid = [
            "",
            "   ",
            "v",
            "1",
            "1.2.3.4",
            "1.2.",
            ".1.2",
            "1.a.0",
            "1.0.0-",
            "1.0.0+",
            "1.0.0-beta..1",
            "v-1.0.0",
            "-1.0.0"
        ]
        for raw in invalid {
            XCTAssertNil(AppVersion(parsing: raw), "Expected nil for '\(raw)'")
        }
    }

    func testNumericAndPrereleaseOrdering() {
        XCTAssertLessThan(AppVersion(parsing: "0.2.0")!, AppVersion(parsing: "0.10.0")!)
        XCTAssertLessThan(AppVersion(parsing: "1.0.0-beta.1")!, AppVersion(parsing: "1.0.0")!)
        XCTAssertLessThan(AppVersion(parsing: "1.0.0-alpha.2")!, AppVersion(parsing: "1.0.0-alpha.10")!)
        XCTAssertLessThan(AppVersion(parsing: "1.0.0-1")!, AppVersion(parsing: "1.0.0-alpha")!)
        XCTAssertLessThan(AppVersion(parsing: "1.0.0-alpha")!, AppVersion(parsing: "1.0.0-alpha.1")!)
        XCTAssertGreaterThan(AppVersion(parsing: "2.0.0")!, AppVersion(parsing: "1.99.99")!)
    }

    func testBuildMetadataComparisonBehavior() {
        let currentWithBuild = AppVersion(major: 0, minor: 1, patch: 0, build: 5)
        let releaseNoBuild = AppVersion(parsing: "v0.1.0")!
        XCTAssertFalse(currentWithBuild < releaseNoBuild)
        XCTAssertFalse(releaseNoBuild < currentWithBuild)

        let olderBuild = AppVersion(major: 0, minor: 1, patch: 0, build: 4)
        XCTAssertLessThan(olderBuild, currentWithBuild)
    }
}
