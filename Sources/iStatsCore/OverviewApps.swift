import Foundation

/// "Who is using what" on Overview: the apps with the highest combined share, and what each uses of everything.
///
/// While the pointer is over the table no row moves, as in `AppTableOrder`.
public struct OverviewApps: Sendable, Equatable {
    public struct Cell: Sendable, Equatable {
        /// Empty without use, "—" without a reading.
        public let text: String
        /// Compared with the largest cell of its column, 0 to 1. Nil for a cell without a tint of its own.
        public let share: Double?
    }

    public struct Row: Sendable, Equatable, Identifiable {
        public var id: String { app.key }
        public let app: AppUsage
        /// Quit, or using next to nothing.
        public let isGone: Bool
    }

    public static let count = 5
    /// From left to right.
    public static let columns: [AppReading] = [.cpu, .memory, .graphics, .disk, .processorPower]

    public private(set) var rows: [Row] = []
    public private(set) var isHeld = false
    private var apps: [AppUsage] = []

    public init() {}

    public mutating func show(_ apps: [AppUsage]) {
        self.apps = apps
        guard isHeld, !rows.isEmpty else { return arrange() }
        let current = Dictionary(apps.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        rows = rows.map { row in current[row.id].map { Row(app: $0, isGone: false) } ?? Row(app: row.app, isGone: true) }
        // Room left by a short list may fill up, below the others.
        let known = Set(rows.map(\.id))
        rows += Self.ranked(apps.filter { !known.contains($0.key) }, in: apps).prefix(max(0, Self.count - rows.count)).map { Row(app: $0, isGone: false) }
    }

    public mutating func hold(_ isHeld: Bool) {
        guard isHeld != self.isHeld else { return }
        self.isHeld = isHeld
        if !isHeld { arrange() }
    }

    private mutating func arrange() { rows = Self.ranked(apps, in: apps).prefix(Self.count).map { Row(app: $0, isGone: false) } }

    /// A share is what an app uses of all that the apps use together, so that no unit counts more than another.
    static func ranked(_ apps: [AppUsage], in all: [AppUsage]) -> [AppUsage] {
        func amount(_ reading: AppReading, _ app: AppUsage) -> Double {
            let value = reading.value(of: app)
            return value.isFinite ? max(0, value) : 0
        }
        // Memory counts twice, because every app always holds some. Graphics do not count: macOS names them for few apps,
        // so a little drawing would be a large share.
        func weight(_ reading: AppReading) -> Double { reading == .memory ? 2 : reading == .graphics ? 0 : 1 }
        let totals = columns.map { column in all.reduce(0) { $0 + amount(column, $1) } }
        func combined(_ app: AppUsage) -> Double {
            var sum = 0.0
            for (column, total) in zip(columns, totals) where total > 0 { sum += weight(column) * amount(column, app) / total }
            return sum
        }
        let shares: [(app: AppUsage, share: Double)] = apps.map { ($0, combined($0)) }.filter { $0.1 > 0 }
        return shares.sorted { a, b in
            a.share != b.share ? a.share > b.share : (a.app.name, a.app.key) < (b.app.name, b.app.key)
        }.map(\.app)
    }

    /// - Parameter missing: Columns whose reading macOS does not give. They say "—", never 0.
    public func cells(of row: Row, missing: Set<AppReading> = [], standard: Units.ByteUnitStandard = .si) -> [Cell] {
        Self.columns.map { column in
            if row.isGone || missing.contains(column) { return Cell(text: "—", share: nil) }
            let value = column.value(of: row.app), text = Self.text(value, of: column, standard: standard)
            guard !text.isEmpty else { return Cell(text: "", share: nil) }
            let largest = rows.filter { !$0.isGone }.map { column.value(of: $0.app) }.max() ?? 0
            return Cell(text: text, share: largest > 0 ? min(1, value / largest) : 0)
        }
    }

    /// As in the app table, but with a whole unit for the disk, and nothing for an app that uses nothing.
    static func text(_ value: Double, of reading: AppReading, standard: Units.ByteUnitStandard) -> String {
        guard value.isFinite, value > 0 else { return "" }
        let text = AppText.value(value, of: reading, standard: standard, width: reading == .processorPower ? .column : .line)
        return ["0%", "0 W"].contains(text) ? "" : text.replacingOccurrences(of: "/s", with: "")
    }
}
