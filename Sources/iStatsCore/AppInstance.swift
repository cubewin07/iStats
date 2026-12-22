import Foundation

/// One running copy of the app.
public struct AppInstance: Equatable, Sendable {
    public let pid: Int32
    public let launchDate: Date?

    public init(pid: Int32, launchDate: Date?) {
        self.pid = pid
        self.launchDate = launchDate
    }

    /// The copies that should quit when `current` starts. The newest copy stays, so opening an updated
    /// download replaces the old one. Ties break on pid, so two copies never quit each other.
    public static func superseded(by current: AppInstance, among others: [AppInstance]) -> [AppInstance] {
        others.filter { other in
            guard other.pid != current.pid else { return false }
            let theirs = other.launchDate ?? .distantPast
            let ours = current.launchDate ?? .distantPast
            return theirs == ours ? other.pid < current.pid : theirs < ours
        }
    }
}

/// Where the app bundle is running from.
public enum InstallLocation: Equatable, Sendable {
    case applications
    /// macOS runs a quarantined download from a random read-only path until it is moved.
    case translocated
    case diskImage
    case downloads
    case other

    public static func classify(bundlePath: String, homeDirectory: String) -> InstallLocation {
        if bundlePath.contains("/AppTranslocation/") { return .translocated }
        if bundlePath.hasPrefix("/Volumes/") { return .diskImage }
        if bundlePath.hasPrefix("/Applications/") || bundlePath.hasPrefix(homeDirectory + "/Applications/") { return .applications }
        if bundlePath.hasPrefix(homeDirectory + "/Downloads/") { return .downloads }
        return .other
    }

    /// Updates and Open at Login stop working once the app moves or disappears from these places.
    public var needsMove: Bool {
        switch self {
        case .translocated, .diskImage, .downloads: return true
        case .applications, .other: return false
        }
    }
}
