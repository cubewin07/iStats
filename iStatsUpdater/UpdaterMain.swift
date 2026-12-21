import AppKit
import Darwin
import Foundation
import OSLog
import iStatsCore

private struct UpdaterArguments {
    let parentPID: Int32
    let targetAppURL: URL
    let stagedAppURL: URL
    let cleanupDirectoryURL: URL?
    let relaunch: Bool

    static func parse(_ arguments: [String]) -> UpdaterArguments? {
        var pid: Int32?
        var targetPath: String?
        var stagedPath: String?
        var cleanupPath: String?
        var relaunch = true

        var index = 1
        while index < arguments.count {
            let arg = arguments[index]
            switch arg {
            case "--pid":
                guard index + 1 < arguments.count, let parsed = Int32(arguments[index + 1]), parsed > 0 else {
                    return nil
                }
                pid = parsed
                index += 2
            case "--target":
                guard index + 1 < arguments.count else { return nil }
                targetPath = arguments[index + 1]
                index += 2
            case "--staged":
                guard index + 1 < arguments.count else { return nil }
                stagedPath = arguments[index + 1]
                index += 2
            case "--cleanup":
                guard index + 1 < arguments.count else { return nil }
                cleanupPath = arguments[index + 1]
                index += 2
            case "--no-relaunch":
                relaunch = false
                index += 1
            default:
                return nil
            }
        }

        guard let parentPID = pid,
              let targetPath, !targetPath.isEmpty,
              let stagedPath, !stagedPath.isEmpty else {
            return nil
        }

        return UpdaterArguments(
            parentPID: parentPID,
            targetAppURL: URL(fileURLWithPath: targetPath),
            stagedAppURL: URL(fileURLWithPath: stagedPath),
            cleanupDirectoryURL: cleanupPath.map { URL(fileURLWithPath: $0) },
            relaunch: relaunch
        )
    }
}

@main
struct UpdaterMain {
    private static let logger = Logger(subsystem: "com.istats.updater", category: "Install")
    private static let maxWaitIterations = 150
    private static let pollIntervalMilliseconds = 100

    static func main() async {
        guard let args = UpdaterArguments.parse(CommandLine.arguments) else {
            logger.error("Invalid arguments passed to iStatsUpdater.")
            exit(2)
        }

        logger.info("Waiting for parent PID \(args.parentPID, privacy: .public) to terminate.")
        let exited = await waitForProcessExit(pid: args.parentPID)
        guard exited else {
            logger.error("Timed out waiting for parent PID \(args.parentPID, privacy: .public) to exit.")
            exit(3)
        }

        do {
            let result = try BundleSwapper().swap(
                stagedApp: args.stagedAppURL,
                into: args.targetAppURL
            )
            logger.info("Replaced bundle at \(result.targetApp.path, privacy: .public).")
        } catch {
            logger.error("Bundle swap failed: \(error.localizedDescription, privacy: .public)")
            // The app has already quit. Reopen the version still in place so the user is not left without iStats.
            // The staging directory is kept: if rollback failed it holds the only ready-to-use copy.
            if args.relaunch, FileManager.default.fileExists(atPath: args.targetAppURL.path) {
                try? await open(args.targetAppURL)
            }
            exit(4)
        }

        if args.relaunch {
            do {
                try await open(args.targetAppURL)
                logger.info("Relaunched updated app at \(args.targetAppURL.path, privacy: .public).")
            } catch {
                logger.error("Failed to relaunch updated app: \(error.localizedDescription, privacy: .public)")
                cleanup(args.cleanupDirectoryURL)
                exit(5)
            }
        }

        cleanup(args.cleanupDirectoryURL)
        exit(0)
    }

    private static func open(_ appURL: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
    }

    private static func waitForProcessExit(pid: Int32) async -> Bool {
        for _ in 0..<maxWaitIterations {
            if kill(pid, 0) != 0 && errno == ESRCH {
                return true
            }
            try? await Task.sleep(for: .milliseconds(pollIntervalMilliseconds))
        }
        return kill(pid, 0) != 0 && errno == ESRCH
    }

    private static func cleanup(_ directory: URL?) {
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory)
    }
}
