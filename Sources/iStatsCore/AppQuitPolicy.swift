import Foundation

/// Which apps iStats offers to quit, and why not the others.
///
/// This only decides whether the button is there. Whoever quits the app must still check that the process with this
/// ID is the same one, because macOS reuses process IDs.
public enum AppQuitPolicy {
    public static let ownBundleID = "com.istats.iStats"
    static let finderBundleID = "com.apple.finder"

    public enum Refusal: String, Sendable, Equatable, CaseIterable {
        case iStats
        case finder
        case system
        case otherAccount
        /// A process of the system or of another account; iStats cannot tell which.
        case systemOrOtherAccount
        /// A command-line tool or a helper. It has no Quit and could lose work without asking.
        case notAnApp
        /// Without a process ID there is nothing to ask.
        case unknown

        /// For the app card, in place of the button.
        public var sentence: String {
            switch self {
            case .iStats: return "This is iStats itself. Quit it from its own menu."
            case .finder: return "macOS needs the Finder, so it can’t be quit here."
            case .system: return "macOS needs this one, so it can’t be quit here."
            case .otherAccount: return "This belongs to another account on this Mac, so it can’t be quit here."
            case .systemOrOtherAccount: return "This belongs to macOS or to another account, so it can’t be quit here."
            case .notAnApp: return "This is not an app of its own, so it can’t be quit here."
            case .unknown: return "iStats can’t tell which process this is, so it can’t be quit here."
            }
        }
    }

    /// Nil if the app may be quit.
    /// - Parameter ownPID: The process ID of iStats, which also covers a copy with another bundle ID.
    public static func refusal(for app: AppUsage, ownPID: Int32) -> Refusal? {
        let bundleID = app.bundleID?.lowercased()
        if app.mainPID == ownPID || app.parts.contains(where: { $0.pid == ownPID })
            || bundleID == ownBundleID.lowercased() {
            return .iStats
        }
        if bundleID == finderBundleID { return .finder }

        // Judged again from the path, so a wrong `owner` alone never allows anything.
        let wouldBeUsers = app.appPath.map {
            AppUsage.owner(executablePath: nil, appPath: $0, belongsToUser: true) == .user
        }
        if wouldBeUsers == false { return .system }
        if app.owner == .system { return wouldBeUsers == true ? .otherAccount : .systemOrOtherAccount }
        // 0 is the kernel and 1 starts everything else.
        guard app.mainPID > 1 else { return .unknown }
        // Apps inside a framework are helpers of another app.
        guard let path = app.appPath, !path.contains(".framework/") else { return .notAnApp }
        return nil
    }
}
