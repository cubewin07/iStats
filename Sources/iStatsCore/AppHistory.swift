import Foundation

/// What the busiest apps used over the last hour, in memory only (ADR 0006).
///
/// Look an app up by `AppUsage.id`. Inside, an app is kept under its path, because of two copies of one
/// app the id moves to the other copy when the older one quits.
public struct AppHistory: Sendable, Equatable {
    /// Apps kept at once.
    public static let appLimit = 40
    /// How far back the readings themselves go.
    public static let recentSeconds: TimeInterval = 120
    /// How far back the minute averages go, and how long an app stays after it was last seen.
    public static let hourSeconds: TimeInterval = 3600

    /// One reading, or the average of a minute. `Float` keeps a point at 32 bytes.
    public struct Point: Sendable, Equatable {
        /// Seconds since 1970: when it was read, or the middle of the minute.
        public let timestamp: TimeInterval
        /// The time this covers. In a minute average it is less than 60 if the app was not seen all the time,
        /// so a share of the whole minute is the value times `seconds / 60`.
        public let seconds: Float
        /// 100 is one core.
        public let cpuPercent: Float
        public let memoryBytes: Float
        /// Read plus written.
        public let diskBytesPerSec: Float
        /// Processor power only (ADR 0019).
        public let energyWatts: Float
        public let gpuPercent: Float

        fileprivate init(timestamp: TimeInterval, seconds: Float, values: SIMD8<Float>) {
            self.timestamp = timestamp
            self.seconds = seconds
            cpuPercent = values[0]
            memoryBytes = values[1]
            diskBytesPerSec = values[2]
            energyWatts = values[3]
            gpuPercent = values[4]
        }

        fileprivate var values: SIMD8<Float> {
            SIMD8(cpuPercent, memoryBytes, diskBytesPerSec, energyWatts, gpuPercent, 0, 0, 0)
        }
    }

    /// One app and what it used. It stays for an hour after the app quits.
    public struct App: Sendable, Equatable, Identifiable {
        /// The app's `AppUsage.id` when it was last seen.
        public fileprivate(set) var id: String
        public private(set) var name: String
        public private(set) var bundleID: String?
        public private(set) var appPath: String?
        public private(set) var owner: AppUsage.Owner
        public private(set) var lastSeen: Date

        // A reading every 2 seconds, and a few more for panels opened in between.
        private var recent = RingBuffer<Point>(capacity: 64)
        private var minutes = RingBuffer<Point>(capacity: 60)
        private var openMinute: Int
        private var openSeconds: Float = 0
        private var openSum = SIMD8<Float>()

        fileprivate init(_ app: AppUsage, at date: Date) {
            id = app.id
            name = app.name
            bundleID = app.bundleID
            appPath = app.appPath
            owner = app.owner
            lastSeen = date
            openMinute = Self.minute(of: date)
        }

        /// The readings of the last two minutes, oldest first.
        public func recentPoints(at date: Date = Date()) -> [Point] {
            let end = date.timeIntervalSince1970
            return recent.elements.filter { $0.timestamp > end - AppHistory.recentSeconds && $0.timestamp <= end }
        }

        /// One average per minute over the last hour, oldest first. Minutes in which the app was not seen are missing.
        public func minutePoints(at date: Date = Date()) -> [Point] {
            let end = date.timeIntervalSince1970
            var points = minutes.elements
            if let openPoint { points.append(openPoint) }
            return points.filter { $0.timestamp > end - AppHistory.hourSeconds }
        }

        fileprivate mutating func add(_ app: AppUsage, at date: Date, seconds: Float) {
            id = app.id
            name = app.name
            bundleID = app.bundleID
            owner = app.owner
            lastSeen = date

            let values = AppHistory.values(of: app)
            recent.append(Point(timestamp: date.timeIntervalSince1970, seconds: seconds, values: values))

            let minute = Self.minute(of: date)
            if minute != openMinute {
                if let openPoint { minutes.append(openPoint) }
                openMinute = minute
                openSeconds = 0
                openSum = .zero
            }
            openSeconds += seconds
            openSum += values * seconds
        }

        /// Average over the whole hour; time in which the app was not seen counts as no use.
        fileprivate func hourAverage(at date: Date) -> SIMD8<Float> {
            minutePoints(at: date).reduce(into: SIMD8<Float>()) { $0 += $1.values * $1.seconds }
                / Float(AppHistory.hourSeconds)
        }

        private var openPoint: Point? {
            guard openSeconds > 0 else { return nil }
            // The middle of the open minute can lie ahead of the last reading.
            let middle = (Double(openMinute) + 0.5) * 60
            return Point(
                timestamp: min(middle, lastSeen.timeIntervalSince1970),
                seconds: openSeconds,
                values: openSum / openSeconds
            )
        }

        private static func minute(of date: Date) -> Int {
            Int((date.timeIntervalSince1970 / 60).rounded(.down))
        }
    }

    private var appsByKey: [String: App] = [:]
    private var lastRecorded: Date?

    public init() {}

    /// Every app kept, in no meaningful order but always the same one.
    public var apps: [App] { appsByKey.values.sorted { $0.id < $1.id } }

    /// The history of the app with this `AppUsage.id`.
    public subscript(id: String) -> App? { appsByKey.values.first { $0.id == id } }

    /// Adds one reading of all apps.
    /// - Parameter seconds: Time since the reading before it, which is what its rates are averages of.
    public mutating func record(_ usage: [AppUsage], at date: Date, seconds: TimeInterval) {
        guard seconds.isFinite, seconds > 0, date >= lastRecorded ?? date else { return }
        lastRecorded = date
        appsByKey = appsByKey.filter { date.timeIntervalSince($0.value.lastSeen) < Self.hourSeconds }

        let current = Dictionary(usage.map { (Self.key(of: $0), $0) }, uniquingKeysWith: { first, _ in first })
        let kept = busiest(with: current, at: date)
        appsByKey = appsByKey.filter { kept.contains($0.key) }
        for (key, app) in current where kept.contains(key) {
            appsByKey[key, default: App(app, at: date)].add(app, at: date, seconds: Float(seconds))
        }
        releaseReusedIDs(current)
    }

    private static func key(of app: AppUsage) -> String { app.appPath ?? app.id }

    fileprivate static func values(of app: AppUsage) -> SIMD8<Float> {
        SIMD8(
            Float(app.cpuPercent), Float(app.memoryBytes), Float(app.diskBytesPerSec),
            Float(app.energyWatts), Float(app.gpuPercent), 0, 0, 0
        )
    }

    /// The apps to keep: those nearest the top in any of the five readings, so that each panel finds its own.
    ///
    /// An app counts with its average over the hour, or with its latest reading if that is higher. Otherwise an
    /// app that has just started could not displace one that has used a little for an hour.
    private func busiest(with current: [String: AppUsage], at date: Date) -> Set<String> {
        let keys = Set(appsByKey.keys).union(current.keys).sorted()
        guard keys.count > Self.appLimit else { return Set(keys) }

        let use = keys.map { key -> SIMD8<Float> in
            let average = appsByKey[key]?.hourAverage(at: date) ?? .zero
            let latest = current[key].map(Self.values(of:)) ?? .zero
            return pointwiseMax(average, latest)
        }
        var bestPlace = [Int](repeating: .max, count: keys.count)
        for reading in 0..<5 {
            let order = keys.indices.filter { use[$0][reading] > 0 }
                .sorted { (use[$1][reading], $0) < (use[$0][reading], $1) }
            for (place, index) in order.enumerated() { bestPlace[index] = min(bestPlace[index], place) }
        }
        let ranked = keys.indices.sorted { (bestPlace[$0], $0) < (bestPlace[$1], $1) }
        return Set(ranked.prefix(Self.appLimit).map { keys[$0] })
    }

    /// When a second copy of an app takes over the id, the copy that had it goes by its path, as a second copy does.
    private mutating func releaseReusedIDs(_ current: [String: AppUsage]) {
        let owners = Dictionary(current.map { ($0.value.id, $0.key) }, uniquingKeysWith: { first, _ in first })
        for (key, app) in appsByKey {
            guard let owner = owners[app.id], owner != key else { continue }
            appsByKey[key] = nil
            if let path = app.appPath {
                var renamed = app
                renamed.id = path
                appsByKey[key] = renamed
            }
        }
    }
}
