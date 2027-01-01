import XCTest
@testable import iStatsCore

final class AppInstanceTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    func testTheNewestCopyStays() {
        let old = AppInstance(pid: 900, launchDate: t0)
        let new = AppInstance(pid: 100, launchDate: t0.addingTimeInterval(5))
        XCTAssertEqual(AppInstance.superseded(by: new, among: [old, new]), [old])
        XCTAssertEqual(AppInstance.superseded(by: old, among: [old, new]), [])
    }

    func testCopiesStartedTogetherNeverQuitEachOther() {
        for date in [t0, nil] {
            let a = AppInstance(pid: 1, launchDate: date)
            let b = AppInstance(pid: 2, launchDate: date)
            let quits = AppInstance.superseded(by: a, among: [a, b]).count + AppInstance.superseded(by: b, among: [a, b]).count
            // Without dates both see the other as older; the pids still have to settle it.
            XCTAssertEqual(quits, 1, "launch date \(String(describing: date))")
        }
    }

    func testInstallLocation() {
        func location(_ path: String) -> InstallLocation {
            InstallLocation.classify(bundlePath: path, homeDirectory: "/Users/sam")
        }
        XCTAssertEqual(location("/Applications/iStats.app"), .applications)
        XCTAssertEqual(location("/Users/sam/Applications/iStats.app"), .applications)
        XCTAssertEqual(location("/private/var/folders/x/T/AppTranslocation/1-2/d/iStats.app"), .translocated)
        XCTAssertEqual(location("/Volumes/iStats/iStats.app"), .diskImage)
        XCTAssertEqual(location("/Users/sam/Downloads/iStats.app"), .downloads)
        XCTAssertEqual(location("/Users/sam/Library/Developer/Xcode/DerivedData/iStats.app"), .other)
        XCTAssertFalse(InstallLocation.other.needsMove)
        XCTAssertTrue(InstallLocation.translocated.needsMove)
    }
}
