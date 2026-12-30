import Foundation

/// Everything one app uses, with the processes inside it.
public struct AppUsage: Sendable, Equatable, Codable, Identifiable {
    /// Whose work this is.
    public enum Owner: String, Sendable, Codable {
        /// An app or tool that belongs to the user.
        case user
        /// Part of macOS, or a process of another account.
        case system
    }

    /// One process inside an app.
    public struct Part: Sendable, Equatable, Codable, Identifiable {
        public var id: Int32 { pid }
        public let pid: Int32
        /// Name of the executable, such as "Safari Networking".
        public let name: String
        public let startDate: Date?
        public let cpuPercent: Double
        public let memoryBytes: UInt64
        public let diskReadBytesPerSec: Double
        public let diskWriteBytesPerSec: Double
        /// Processor power in watts. Graphics power is not included (ADR 0019).
        public let energyWatts: Double
        public let gpuPercent: Double

        public init(
            pid: Int32,
            name: String,
            startDate: Date? = nil,
            cpuPercent: Double = 0,
            memoryBytes: UInt64 = 0,
            diskReadBytesPerSec: Double = 0,
            diskWriteBytesPerSec: Double = 0,
            energyWatts: Double = 0,
            gpuPercent: Double = 0
        ) {
            self.pid = pid
            self.name = name
            self.startDate = startDate
            self.cpuPercent = cpuPercent
            self.memoryBytes = memoryBytes
            self.diskReadBytesPerSec = diskReadBytesPerSec
            self.diskWriteBytesPerSec = diskWriteBytesPerSec
            self.energyWatts = energyWatts
            self.gpuPercent = gpuPercent
        }
    }

    /// Bundle ID, else app path, else name. Stays the same when the app restarts.
    public let id: String
    public let name: String
    public let bundleID: String?
    /// Path of the app bundle; nil for a process outside an app.
    public let appPath: String?
    /// The app's own process, or the one that started first if that is not running.
    public let mainPID: Int32
    /// When the main process started.
    public let startDate: Date?
    public let owner: Owner
    /// 100 is one core.
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    public let diskReadBytesPerSec: Double
    public let diskWriteBytesPerSec: Double
    /// Processor power in watts. Graphics power is not included (ADR 0019).
    public let energyWatts: Double
    /// Never above 100, so it can be less than the sum of the parts.
    public let gpuPercent: Double
    /// The processes inside, most memory first.
    public let parts: [Part]

    public var diskBytesPerSec: Double { diskReadBytesPerSec + diskWriteBytesPerSec }

    /// Adds up `parts`.
    public init(
        id: String,
        name: String,
        bundleID: String? = nil,
        appPath: String? = nil,
        mainPID: Int32,
        startDate: Date? = nil,
        owner: Owner = .user,
        parts: [Part]
    ) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.appPath = appPath
        self.mainPID = mainPID
        self.startDate = startDate
        self.owner = owner
        self.cpuPercent = parts.reduce(0) { $0 + $1.cpuPercent }
        self.memoryBytes = parts.reduce(0) { $0 + $1.memoryBytes }
        self.diskReadBytesPerSec = parts.reduce(0) { $0 + $1.diskReadBytesPerSec }
        self.diskWriteBytesPerSec = parts.reduce(0) { $0 + $1.diskWriteBytesPerSec }
        self.energyWatts = parts.reduce(0) { $0 + $1.energyWatts }
        self.gpuPercent = min(100, parts.reduce(0) { $0 + $1.gpuPercent })
        self.parts = parts.sorted {
            $0.memoryBytes != $1.memoryBytes ? $0.memoryBytes > $1.memoryBytes : $0.pid < $1.pid
        }
    }

    /// Too little to list: under 0.1% CPU and 10 MB, and no disk, graphics or power use.
    public var isNegligible: Bool {
        cpuPercent < 0.1 && memoryBytes < 10_000_000
            && diskBytesPerSec == 0 && gpuPercent == 0 && energyWatts == 0
    }

    /// Whose work an executable is. Apps that come with macOS, such as Safari, are the user's:
    /// people open and quit them. So are command-line tools in `/bin` and `/usr/bin`.
    public static func owner(executablePath: String?, appPath: String?, belongsToUser: Bool) -> Owner {
        guard belongsToUser, let path = appPath ?? executablePath else { return .system }
        if let appPath, appPath.contains("/Applications/"), !appPath.contains(".framework/") { return .user }
        let systemFolders = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]
        return systemFolders.contains { path.hasPrefix($0) } ? .system : .user
    }
}
