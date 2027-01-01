import Foundation

extension AppUsage {
    /// Names one app for as long as it is on screen. Unlike `id`, it never moves to a second copy of the app when the
    /// first one quits, so an open card cannot change to the other copy.
    public var key: String { appPath ?? id }
}

extension AppReading {
    public func value(of app: AppUsage) -> Double {
        switch self {
        case .cpu: return app.cpuPercent
        case .memory: return Double(app.memoryBytes)
        case .disk: return app.diskBytesPerSec
        case .processorPower: return app.energyWatts
        case .graphics: return app.gpuPercent
        }
    }

    func value(of part: AppUsage.Part) -> Double {
        switch self {
        case .cpu: return part.cpuPercent
        case .memory: return Double(part.memoryBytes)
        case .disk: return part.diskReadBytesPerSec + part.diskWriteBytesPerSec
        case .processorPower: return part.energyWatts
        case .graphics: return part.gpuPercent
        }
    }

    /// What a panel sorts its apps by at first.
    public init(for destination: PanelDestination) {
        switch destination.category {
        case .memory: self = .memory
        case .gpu: self = .graphics
        case .disk: self = .disk
        case .power: self = .processorPower
        case .cpu, .thermal, .fan, .network, nil: self = .cpu
        }
    }
}

/// The rows of the app table and their order.
///
/// While the order is held, no row moves: numbers change in place, an app that is gone leaves its row behind, and new
/// apps come last. Otherwise a click could reach another app than the one under the pointer.
public struct AppTableOrder: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public var id: String { app.key }
        /// The last reading of this app.
        public let app: AppUsage
        /// Quit, or using next to nothing: iStats does not list either.
        public let isGone: Bool
    }

    public private(set) var reading: AppReading
    public private(set) var isHeld = false
    public private(set) var rows: [Row] = []
    /// The largest value of `reading`, which fills its cell.
    public private(set) var largest = 0.0
    private var apps: [AppUsage] = []

    public init(reading: AppReading) { self.reading = reading }

    public mutating func show(_ apps: [AppUsage]) {
        self.apps = apps
        guard isHeld, !rows.isEmpty else { return arrange() }
        let current = Dictionary(apps.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Set(rows.map(\.id))
        rows = rows.map { row in current[row.id].map { Row(app: $0, isGone: false) } ?? Row(app: row.app, isGone: true) }
            + sorted(apps.filter { !known.contains($0.key) })
        measure()
    }

    /// Someone clicked a heading, so the rows move at once, also under the pointer.
    public mutating func sort(by reading: AppReading) {
        self.reading = reading
        arrange()
    }

    public mutating func hold(_ isHeld: Bool) {
        guard isHeld != self.isHeld else { return }
        self.isHeld = isHeld
        if !isHeld { arrange() }
    }

    /// The rows whose app name contains the text, whatever its case and accents.
    public func rows(matching query: String) -> [Row] {
        let query = Self.plain(query).trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? rows : rows.filter { Self.plain($0.app.name).contains(query) }
    }

    private static func plain(_ text: String) -> String {
        // "Latin-ASCII" also turns letters such as đ and ø, which carry no separate accent, into d and o.
        let latin = text.applyingTransform(StringTransform("Latin-ASCII"), reverse: false) ?? text
        return latin.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private mutating func arrange() {
        rows = sorted(apps)
        measure()
    }

    private mutating func measure() {
        let reading = self.reading
        largest = rows.filter { !$0.isGone }.map { reading.value(of: $0.app) }.max() ?? 0
    }

    private func sorted(_ apps: [AppUsage]) -> [Row] {
        apps.sorted {
            let (a, b) = (reading.value(of: $0), reading.value(of: $1))
            return a != b ? a > b : ($0.name, $0.key) < ($1.name, $1.key)
        }
        .map { Row(app: $0, isGone: false) }
    }
}

/// The processes inside an app that have the same name.
public struct AppPartGroup: Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let count: Int
    public let value: Double

    /// "swift-frontend, 9 of them".
    public var title: String { count == 1 ? name : "\(name), \(count) of them" }

    /// Largest first.
    public static func groups(of app: AppUsage, by reading: AppReading) -> [AppPartGroup] {
        Dictionary(grouping: app.parts, by: \.name)
            .map { AppPartGroup(name: $0, count: $1.count, value: $1.reduce(0) { $0 + reading.value(of: $1) }) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.name < $1.name }
    }
}

/// Numbers and words about one app, as on the boards. A small use is never written as 0, except for watts in a column.
public enum AppText {
    /// Whether a number has a column or a whole line to itself.
    public enum Width: Sendable { case column, line }

    public static func value(
        _ value: Double, of reading: AppReading, standard: Units.ByteUnitStandard = .si, width: Width = .line
    ) -> String {
        guard value.isFinite, value >= 0 else { return "—" }
        switch reading {
        case .cpu, .graphics:
            return value >= 0.05 && value < 0.95 ? String(format: "%.1f%%", value) : "\(Int(value.rounded()))%"
        case .memory:
            // Memory is sold, and counted by Activity Monitor, in units of 1024.
            let megabytes = value / 1_048_576
            if megabytes < 1 { return value > 0 ? "<1 MB" : "0 MB" }
            if megabytes < 99.5 { return "\(Int(megabytes.rounded())) MB" }
            return String(format: megabytes < 99.5 * 1024 ? "%.1f GB" : "%.0f GB", megabytes / 1024)
        case .disk:
            let base = standard == .si ? 1000.0 : 1024.0
            let megabytes = value / (base * base)
            let unit = width == .column ? "M" : standard == .si ? "MB/s" : "MiB/s"
            if megabytes == 0 { return width == .column ? "0" : "0 \(unit)" }
            if megabytes < 0.05 { return "<0.1 \(unit)" }
            return String(format: megabytes < 9.95 ? "%.1f %@" : "%.0f %@", megabytes, unit)
        case .processorPower:
            if value == 0 { return "0 W" }
            // A column has no room for "<0.01 W".
            if value < 0.005 { return width == .column ? "0 W" : "<0.01 W" }
            return String(format: value < 0.995 ? "%.2f W" : value < 99.95 ? "%.1f W" : "%.0f W", value)
        }
    }

    /// "14 processes, open for 3 h 12 m", or "Part of macOS, running for 6 days".
    public static func subtitle(of app: AppUsage, refusal: AppQuitPolicy.Refusal?, at date: Date) -> String {
        let isPartOfMacOS = refusal == .system || refusal == .finder
        let who = isPartOfMacOS ? "Part of macOS" : app.parts.count == 1 ? "1 process" : "\(app.parts.count) processes"
        guard let start = app.startDate, date >= start else { return who }
        let isOpened = refusal == nil || refusal == .iStats
        return "\(who), \(isOpened ? "open" : "running") for \(duration(date.timeIntervalSince(start)))"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        switch minutes {
        case ..<1: return "less than a minute"
        case ..<60: return "\(minutes) m"
        case ..<1440: return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) m"
        default: return minutes < 2880 ? "1 day" : "\(minutes / 1440) days"
        }
    }
}

/// What one reading of an app did over time, for the lines on the app card.
public struct AppTrace: Sendable, Equatable {
    /// Oldest first. The last one is the number beside the line.
    public let points: [ChartPoint]
    /// The time the line shows: the last hour, or as much of it as the app was watched. Never less than two minutes.
    public let start: TimeInterval
    public let end: TimeInterval
    /// The time between two points.
    public let interval: TimeInterval

    /// Fewer minutes than this are too few points for a curve.
    static let fewestMinutes = 5

    /// - Parameter current: The latest reading, or nil if the app is not in it.
    public init(history: AppHistory.App?, reading: AppReading, current: Double?, at date: Date) {
        end = date.timeIntervalSince1970
        let minutes = history?.minutePoints(at: date) ?? []
        let usesMinutes = minutes.count >= Self.fewestMinutes
        interval = usesMinutes ? 60 : 2
        var points = (usesMinutes ? minutes : history?.recentPoints(at: date) ?? [])
            .map { ChartPoint(timestamp: $0.timestamp, value: reading.value(of: $0)) }
            .filter { $0.timestamp < date.timeIntervalSince1970 }
        if let current, current.isFinite {
            // The average of the minute going on would only bend the end of the line.
            if usesMinutes, let last = points.last, end - last.timestamp < 60 { points.removeLast() }
            points.append(ChartPoint(timestamp: end, value: current))
        }
        self.points = points
        start = min(points.first?.timestamp ?? end, end - AppHistory.recentSeconds)
    }

    /// "over the last 42 minutes".
    public var spokenSpan: String { "over the last \(Int(((end - start) / 60).rounded())) minutes" }
}
