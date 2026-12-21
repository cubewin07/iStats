import Foundation

/// Outcome of disposing the replaced backup `.app` bundle.
public enum BackupDisposition: Equatable, Sendable {
    case trashed(URL?)
    case removed
}

/// Summary returned after a successful bundle replacement.
public struct BundleSwapResult: Equatable, Sendable {
    public let targetApp: URL
    public let backupDisposition: BackupDisposition

    public init(targetApp: URL, backupDisposition: BackupDisposition) {
        self.targetApp = targetApp
        self.backupDisposition = backupDisposition
    }
}

/// Errors emitted by `BundleSwapper`.
public enum BundleSwapError: LocalizedError, Equatable, Sendable {
    case stagedAppMissing(URL)
    case targetAppMissing(URL)
    case targetDirectoryNotWritable(URL)
    case backupMoveFailed(String)
    case swapFailed(reason: String, rolledBack: Bool)

    public var errorDescription: String? {
        switch self {
        case .stagedAppMissing(let url):
            return "Staged app bundle does not exist at \(url.path)."
        case .targetAppMissing(let url):
            return "Target app bundle does not exist at \(url.path)."
        case .targetDirectoryNotWritable(let url):
            return "Destination folder \(url.path) is not writable."
        case .backupMoveFailed(let reason):
            return "Failed to move existing app aside before update: \(reason)"
        case .swapFailed(let reason, let rolledBack):
            return rolledBack
                ? "Failed to move updated app into place (\(reason)). Previous version was restored."
                : "Failed to move updated app into place (\(reason)). Rollback also failed."
        }
    }
}

/// Minimal `FileManager` abstraction so `BundleSwapper` rollback paths are deterministically testable.
public protocol BundleSwapFileOperations: Sendable {
    func fileExists(atPath path: String) -> Bool
    func isWritableFile(atPath path: String) -> Bool
    func moveItem(at srcURL: URL, to dstURL: URL) throws
    func trashItem(at url: URL) throws -> URL?
    func removeItem(at url: URL) throws
}

public struct DefaultBundleSwapFileOperations: BundleSwapFileOperations {
    public init() {}

    public func fileExists(atPath path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    public func isWritableFile(atPath path: String) -> Bool {
        FileManager.default.isWritableFile(atPath: path)
    }

    public func moveItem(at srcURL: URL, to dstURL: URL) throws {
        try FileManager.default.moveItem(at: srcURL, to: dstURL)
    }

    public func trashItem(at url: URL) throws -> URL? {
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }

    public func removeItem(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

/// Safely swaps a staged `.app` bundle into place with same-parent atomic backup and rollback.
public struct BundleSwapper: Sendable {
    private let fileOps: any BundleSwapFileOperations

    public init(fileOps: any BundleSwapFileOperations = DefaultBundleSwapFileOperations()) {
        self.fileOps = fileOps
    }

    public func swap(stagedApp: URL, into targetApp: URL) throws -> BundleSwapResult {
        guard fileOps.fileExists(atPath: stagedApp.path) else {
            throw BundleSwapError.stagedAppMissing(stagedApp)
        }
        guard fileOps.fileExists(atPath: targetApp.path) else {
            throw BundleSwapError.targetAppMissing(targetApp)
        }

        let targetParent = targetApp.deletingLastPathComponent()
        guard fileOps.isWritableFile(atPath: targetParent.path) else {
            throw BundleSwapError.targetDirectoryNotWritable(targetParent)
        }

        let backupURL = targetParent.appendingPathComponent(
            ".\(targetApp.lastPathComponent).backup-\(UUID().uuidString)"
        )

        do {
            try fileOps.moveItem(at: targetApp, to: backupURL)
        } catch {
            throw BundleSwapError.backupMoveFailed(error.localizedDescription)
        }

        do {
            try fileOps.moveItem(at: stagedApp, to: targetApp)
        } catch {
            var rolledBack = false
            // A cross-volume move is a copy, so a failure can leave a partial bundle that blocks the rollback.
            // The original already lives at `backupURL`; anything at `targetApp` here is that partial copy.
            if fileOps.fileExists(atPath: targetApp.path) {
                try? fileOps.removeItem(at: targetApp)
            }
            do {
                try fileOps.moveItem(at: backupURL, to: targetApp)
                rolledBack = true
            } catch {
                rolledBack = false
            }
            throw BundleSwapError.swapFailed(reason: error.localizedDescription, rolledBack: rolledBack)
        }

        let disposition: BackupDisposition
        if let trashedURL = try? fileOps.trashItem(at: backupURL) {
            disposition = .trashed(trashedURL)
        } else {
            try? fileOps.removeItem(at: backupURL)
            disposition = .removed
        }

        return BundleSwapResult(targetApp: targetApp, backupDisposition: disposition)
    }
}
