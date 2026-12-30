import AppKit
import Darwin
import iStatsCore

/// The part of `NSRunningApplication` that quitting needs. Tests use a stand-in, so they never touch a real app.
@MainActor
protocol QuittableApp: AnyObject {
    var bundleIdentifier: String? { get }
    var bundleURL: URL? { get }
    var isTerminated: Bool { get }
    func terminate() -> Bool
    func forceTerminate() -> Bool
}

extension NSRunningApplication: QuittableApp {}

/// Where running apps are found.
@MainActor
protocol QuittableApps {
    func app(pid: Int32) -> (any QuittableApp)?
    /// When the process with this ID started, from the same source as `AppUsage.startDate`.
    func startDate(of pid: Int32) async -> Date?
}

struct MacQuittableApps: QuittableApps {
    func app(pid: Int32) -> (any QuittableApp)? {
        NSRunningApplication(processIdentifier: pid)
    }

    /// Not `NSRunningApplication.launchDate`: many apps have none, also ordinary ones with a window.
    func startDate(of pid: Int32) async -> Date? {
        await Task.detached(priority: .userInitiated) { () -> Date? in
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            return Date(timeIntervalSince1970:
                Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000)
        }.value
    }
}

/// Asks an app to quit and says what came of it (ADR 0019). It remembers whom it asked only until iStats quits.
///
/// Call it only after a click on a named button.
@MainActor
final class AppQuitter {
    static let shared = AppQuitter()

    enum Refusal: Equatable {
        case notAllowed(AppQuitPolicy.Refusal)
        /// The process is gone, or its ID now belongs to another one.
        case noLongerRunning
        /// Force Quit loses unsaved work, so the app must have had a chance to quit by itself.
        case notAskedBefore
        /// macOS did not pass the request on.
        case notSent
    }

    enum Report: Equatable {
        case refused(Refusal)
        case asked
        case hasQuit
        /// It may be showing a question about unsaved work.
        case stillOpen

        func sentence(appName: String) -> String {
            switch self {
            case .refused(.notAllowed(let reason)): return reason.sentence
            case .refused(.noLongerRunning): return "\(appName) is no longer running."
            case .refused(.notAskedBefore): return "Ask \(appName) to quit first."
            case .refused(.notSent): return "macOS couldn’t ask \(appName) to quit."
            case .asked: return "Asked \(appName) to quit"
            case .hasQuit: return "\(appName) has quit"
            case .stillOpen: return "\(appName) is still open"
            }
        }
    }

    /// A process ID alone is not enough, because macOS reuses them.
    private struct Target: Hashable {
        let pid: Int32
        let startDate: Date
    }

    private let apps: any QuittableApps
    private let ownPID: Int32
    private let patience: Duration
    private let checkInterval: Duration
    private var asked: Set<Target> = []

    init(
        apps: any QuittableApps = MacQuittableApps(),
        ownPID: Int32 = ProcessInfo.processInfo.processIdentifier,
        patience: Duration = .seconds(10),
        checkInterval: Duration = .milliseconds(500)
    ) {
        self.apps = apps
        self.ownPID = ownPID
        self.patience = patience
        self.checkInterval = checkInterval
    }

    /// Whether this running copy of the app was already asked to quit, so Force Quit may be offered.
    func canForceQuit(_ app: AppUsage) -> Bool {
        AppQuitPolicy.refusal(for: app, ownPID: ownPID) == nil && Self.target(app).map(asked.contains) == true
    }

    /// Asks the app to quit, as its own Quit command does. It can still ask about unsaved work or stay open.
    /// - Parameter report: Called once with a refusal, or with `asked` and then `hasQuit` or `stillOpen`.
    ///   Cancelling the task ends the waiting without a last report; the request itself stands.
    func quit(_ app: AppUsage, report: (Report) -> Void) async {
        await request(app, isForced: false, report: report)
    }

    /// Ends the app at once; unsaved work is lost. The caller must have asked the person first.
    func forceQuit(_ app: AppUsage, report: (Report) -> Void) async {
        await request(app, isForced: true, report: report)
    }

    private func request(_ app: AppUsage, isForced: Bool, report: (Report) -> Void) async {
        if let refusal = AppQuitPolicy.refusal(for: app, ownPID: ownPID) {
            return report(.refused(.notAllowed(refusal)))
        }
        guard let target = Self.target(app) else { return report(.refused(.noLongerRunning)) }
        guard !isForced || asked.contains(target) else { return report(.refused(.notAskedBefore)) }

        // First the app, then its start time: should the ID change hands in between, the times differ.
        guard let running = apps.app(pid: target.pid),
              await apps.startDate(of: target.pid) == target.startDate,
              Self.isSameApp(running, app), !running.isTerminated
        else {
            asked.remove(target)
            return report(.refused(.noLongerRunning))
        }
        guard isForced ? running.forceTerminate() : running.terminate() else { return report(.refused(.notSent)) }
        asked.insert(target)
        report(.asked)

        let clock = ContinuousClock()
        let deadline = clock.now + patience
        while !running.isTerminated {
            guard clock.now < deadline else { return report(.stillOpen) }
            // `isTerminated` changes only when the main run loop turns, which sleeping lets it do.
            do { try await clock.sleep(for: checkInterval) } catch { return }
        }
        asked.remove(target)
        report(.hasQuit)
    }

    private static func target(_ app: AppUsage) -> Target? {
        app.startDate.map { Target(pid: app.mainPID, startDate: $0) }
    }

    /// Also false when only a helper of the app is left running.
    private static func isSameApp(_ running: any QuittableApp, _ app: AppUsage) -> Bool {
        if let bundleID = app.bundleID {
            return running.bundleIdentifier?.caseInsensitiveCompare(bundleID) == .orderedSame
        }
        guard let path = app.appPath, let url = running.bundleURL else { return false }
        return url.resolvingSymlinksInPath().path == URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }
}
