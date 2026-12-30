import XCTest
@testable import iStatsCore

final class AppQuitPolicyTests: XCTestCase {

    private func refusal(
        _ bundleID: String?, _ path: String?, owner: AppUsage.Owner = .user, pid: Int32 = 400, parts: [Int32] = []
    ) -> AppQuitPolicy.Refusal? {
        let app = AppUsage(
            id: bundleID ?? path ?? "tool", name: "App", bundleID: bundleID, appPath: path, mainPID: pid, owner: owner,
            parts: ([pid] + parts).map { .init(pid: $0, name: "part") }
        )
        return AppQuitPolicy.refusal(for: app, ownPID: 999)
    }

    func testOrdinaryAppsCanBeQuit() {
        XCTAssertNil(refusal("com.apple.dt.Xcode", "/Applications/Xcode.app"))
        XCTAssertNil(refusal("com.apple.calculator", "/System/Applications/Calculator.app"), "Comes with macOS")
        XCTAssertNil(refusal("com.apple.Safari", "/System/Cryptexes/App/System/Applications/Safari.app"))
        XCTAssertNil(refusal("org.example.game", "/Users/kim/Games/Game.app"))
        XCTAssertNil(refusal(nil, "/Applications/Old Tool.app"), "An app without a bundle ID")
    }

    func testIStatsItself() {
        XCTAssertEqual(refusal("com.istats.iStats", "/Applications/iStats.app"), .iStats, "Also another copy")
        XCTAssertEqual(refusal("COM.ISTATS.ISTATS", "/Applications/iStats.app"), .iStats)
        XCTAssertEqual(refusal("dev.local", "/tmp/iStats.app", pid: 999), .iStats)
        XCTAssertEqual(refusal("dev.local", "/tmp/iStats.app", parts: [999]), .iStats)
    }

    func testFinderEvenIfItCountsAsTheUsers() {
        let path = "/System/Library/CoreServices/Finder.app"
        XCTAssertEqual(refusal("com.apple.finder", path, owner: .system), .finder)
        XCTAssertEqual(refusal("com.apple.finder", path, owner: .user), .finder)
    }

    func testSystemProcesses() {
        let dock = "/System/Library/CoreServices/Dock.app"
        XCTAssertEqual(refusal("com.apple.dock", dock, owner: .system), .system)
        XCTAssertEqual(refusal("com.apple.dock", dock, owner: .user), .system, "The owner alone is not enough")
        XCTAssertEqual(refusal(nil, nil, owner: .system), .systemOrOtherAccount)
    }

    func testAnotherAccount() {
        XCTAssertEqual(refusal("com.apple.dt.Xcode", "/Applications/Xcode.app", owner: .system), .otherAccount)
    }

    func testToolsAndHelpers() {
        XCTAssertEqual(refusal(nil, nil), .notAnApp, "Such as node or zsh")
        XCTAssertEqual(
            refusal("com.example.helper", "/Applications/A.app/Contents/Frameworks/B.framework/Versions/A/Helper.app"),
            .notAnApp
        )
    }

    func testImpossibleProcessIDs() {
        for pid: Int32 in [-1, 0, 1] {
            XCTAssertEqual(refusal("org.example.game", "/Applications/Game.app", pid: pid), .unknown)
        }
    }

    func testEveryRefusalHasItsOwnSentence() {
        let sentences = AppQuitPolicy.Refusal.allCases.map(\.sentence)
        XCTAssertEqual(Set(sentences).count, sentences.count)
        XCTAssertTrue(sentences.allSatisfy { $0.hasSuffix(".") })
    }
}
