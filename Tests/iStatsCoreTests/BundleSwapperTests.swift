import XCTest
@testable import iStatsCore

final class BundleSwapperTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("iStatsBundleSwapperTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    private func makeDummyApp(at url: URL, marker: String) throws {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try marker.write(
            to: contents.appendingPathComponent("marker.txt"),
            atomically: true,
            encoding: .utf8
        )
    }

    func testSuccessfulSwapReplacesBundleAndDisposesBackup() throws {
        let targetApp = tempRoot.appendingPathComponent("InstallDir/iStats.app", isDirectory: true)
        let stagedApp = tempRoot.appendingPathComponent("Staging/iStats.app", isDirectory: true)
        try makeDummyApp(at: targetApp, marker: "v1")
        try makeDummyApp(at: stagedApp, marker: "v2")

        // Use removeItem fallback in unit tests so we don't pollute the user's real Trash.
        struct NoTrashOps: BundleSwapFileOperations {
            let base = DefaultBundleSwapFileOperations()
            func fileExists(atPath path: String) -> Bool { base.fileExists(atPath: path) }
            func isWritableFile(atPath path: String) -> Bool { base.isWritableFile(atPath: path) }
            func moveItem(at srcURL: URL, to dstURL: URL) throws { try base.moveItem(at: srcURL, to: dstURL) }
            func trashItem(at url: URL) throws -> URL? { throw NSError(domain: "Test", code: 1) }
            func removeItem(at url: URL) throws { try base.removeItem(at: url) }
        }

        let swapper = BundleSwapper(fileOps: NoTrashOps())
        let result = try swapper.swap(stagedApp: stagedApp, into: targetApp)

        XCTAssertEqual(result.targetApp, targetApp)
        XCTAssertEqual(result.backupDisposition, .removed)

        let installedMarker = try String(
            contentsOf: targetApp.appendingPathComponent("Contents/marker.txt"),
            encoding: .utf8
        )
        XCTAssertEqual(installedMarker, "v2")
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedApp.path))

        let installDirEntries = try FileManager.default.contentsOfDirectory(atPath: targetApp.deletingLastPathComponent().path)
        XCTAssertEqual(installDirEntries, ["iStats.app"])
    }

    func testMissingStagedOrTargetFailsBeforeModifyingFiles() throws {
        let targetApp = tempRoot.appendingPathComponent("iStats.app", isDirectory: true)
        let missingStaged = tempRoot.appendingPathComponent("Missing.app", isDirectory: true)
        try makeDummyApp(at: targetApp, marker: "v1")

        let swapper = BundleSwapper()
        XCTAssertThrowsError(try swapper.swap(stagedApp: missingStaged, into: targetApp)) { error in
            XCTAssertEqual(error as? BundleSwapError, .stagedAppMissing(missingStaged))
        }

        let missingTarget = tempRoot.appendingPathComponent("MissingTarget.app", isDirectory: true)
        XCTAssertThrowsError(try swapper.swap(stagedApp: targetApp, into: missingTarget)) { error in
            XCTAssertEqual(error as? BundleSwapError, .targetAppMissing(missingTarget))
        }
    }

    func testNonWritableTargetParentThrowsError() throws {
        let targetApp = tempRoot.appendingPathComponent("iStats.app", isDirectory: true)
        let stagedApp = tempRoot.appendingPathComponent("Staged/iStats.app", isDirectory: true)
        try makeDummyApp(at: targetApp, marker: "v1")
        try makeDummyApp(at: stagedApp, marker: "v2")

        struct ReadOnlyParentOps: BundleSwapFileOperations {
            let base = DefaultBundleSwapFileOperations()
            func fileExists(atPath path: String) -> Bool { base.fileExists(atPath: path) }
            func isWritableFile(atPath path: String) -> Bool { false }
            func moveItem(at srcURL: URL, to dstURL: URL) throws { try base.moveItem(at: srcURL, to: dstURL) }
            func trashItem(at url: URL) throws -> URL? { nil }
            func removeItem(at url: URL) throws { try base.removeItem(at: url) }
        }

        let swapper = BundleSwapper(fileOps: ReadOnlyParentOps())
        XCTAssertThrowsError(try swapper.swap(stagedApp: stagedApp, into: targetApp)) { error in
            XCTAssertEqual(error as? BundleSwapError, .targetDirectoryNotWritable(tempRoot))
        }
    }

    func testRollsBackBackupWhenStagedMoveFails() throws {
        let targetApp = tempRoot.appendingPathComponent("InstallDir/iStats.app", isDirectory: true)
        let stagedApp = tempRoot.appendingPathComponent("Staging/iStats.app", isDirectory: true)
        try makeDummyApp(at: targetApp, marker: "v1")
        try makeDummyApp(at: stagedApp, marker: "v2")

        final class FailSecondMoveOps: BundleSwapFileOperations, @unchecked Sendable {
            let base = DefaultBundleSwapFileOperations()
            var moveCount = 0

            func fileExists(atPath path: String) -> Bool { base.fileExists(atPath: path) }
            func isWritableFile(atPath path: String) -> Bool { base.isWritableFile(atPath: path) }
            func moveItem(at srcURL: URL, to dstURL: URL) throws {
                moveCount += 1
                if moveCount == 2 {
                    throw NSError(domain: "TestSwap", code: 42, userInfo: [NSLocalizedDescriptionKey: "Simulated move failure"])
                }
                try base.moveItem(at: srcURL, to: dstURL)
            }
            func trashItem(at url: URL) throws -> URL? { nil }
            func removeItem(at url: URL) throws { try base.removeItem(at: url) }
        }

        let swapper = BundleSwapper(fileOps: FailSecondMoveOps())
        XCTAssertThrowsError(try swapper.swap(stagedApp: stagedApp, into: targetApp)) { error in
            guard case .swapFailed(_, let rolledBack) = error as? BundleSwapError else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertTrue(rolledBack)
        }

        // Original v1 app must still be intact at targetApp.
        let marker = try String(contentsOf: targetApp.appendingPathComponent("Contents/marker.txt"), encoding: .utf8)
        XCTAssertEqual(marker, "v1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedApp.path))
    }

    func testRollsBackWhenFailedMoveLeavesPartialBundle() throws {
        let targetApp = tempRoot.appendingPathComponent("InstallDir/iStats.app", isDirectory: true)
        let stagedApp = tempRoot.appendingPathComponent("Staging/iStats.app", isDirectory: true)
        try makeDummyApp(at: targetApp, marker: "v1")
        try makeDummyApp(at: stagedApp, marker: "v2")

        /// Mimics a cross-volume move that runs out of space midway through the copy.
        struct PartialCopyOps: BundleSwapFileOperations {
            let stagedPath: String
            let base = DefaultBundleSwapFileOperations()
            func fileExists(atPath path: String) -> Bool { base.fileExists(atPath: path) }
            func isWritableFile(atPath path: String) -> Bool { base.isWritableFile(atPath: path) }
            func moveItem(at srcURL: URL, to dstURL: URL) throws {
                if srcURL.path == stagedPath {
                    try FileManager.default.createDirectory(at: dstURL, withIntermediateDirectories: true)
                    throw NSError(domain: "TestSwap", code: 28)
                }
                try base.moveItem(at: srcURL, to: dstURL)
            }
            func trashItem(at url: URL) throws -> URL? { nil }
            func removeItem(at url: URL) throws { try base.removeItem(at: url) }
        }

        let swapper = BundleSwapper(fileOps: PartialCopyOps(stagedPath: stagedApp.path))
        XCTAssertThrowsError(try swapper.swap(stagedApp: stagedApp, into: targetApp)) { error in
            guard case .swapFailed(_, let rolledBack) = error as? BundleSwapError else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertTrue(rolledBack)
        }

        let marker = try String(contentsOf: targetApp.appendingPathComponent("Contents/marker.txt"), encoding: .utf8)
        XCTAssertEqual(marker, "v1")
    }
}
