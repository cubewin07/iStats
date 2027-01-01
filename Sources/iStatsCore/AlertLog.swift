import Foundation

/// One time an alert's condition was met, from when it began until it cleared.
public struct AlertRecord: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: AlertKind
    /// The condition in a few words, such as "CPU above 90%".
    public internal(set) var condition: String
    /// The full sentence with the value measured when it was raised.
    public internal(set) var detail: String
    public let since: Date
    /// Nil while the condition is still going on.
    public internal(set) var endedAt: Date?
    /// The user hid it from the panel. It comes back with the next banner.
    public internal(set) var isDismissed = false

    public var isActive: Bool { endedAt == nil }

    /// One line for the panel, such as "CPU above 90% for 3 min".
    public func statusText(now: Date) -> String {
        guard kind.showsDuration, let duration = Self.durationText(now.timeIntervalSince(since)) else { return condition }
        return "\(condition) for \(duration)"
    }

    /// How long an ended alert lasted. Nil under a minute, or while it is still going on.
    public var lengthText: String? {
        endedAt.flatMap { Self.durationText($0.timeIntervalSince(since)) }
    }

    /// Minutes, hours or days in one unit. Nil under a minute.
    static func durationText(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= 60 else { return nil }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 48 * 60 { return "\(minutes / 60) h" }
        return "\(minutes / (24 * 60)) days"
    }
}

/// Alerts going on now and the latest ones that ended, newest first. In memory only (ADR 0006).
public struct AlertLog: Equatable, Sendable {
    public static let capacity = 20
    /// A condition that returns silently within this time continues its previous record.
    static let continuationWindow: TimeInterval = 900

    public private(set) var records: [AlertRecord] = []
    private var nextID = 0

    public init() {}

    /// Alerts going on now, including hidden ones.
    public var active: [AlertRecord] { records.filter(\.isActive) }

    /// Alerts the panel shows, problems before good news.
    public var visible: [AlertRecord] {
        let shown = records.filter { $0.isActive && !$0.isDismissed }
        return shown.filter { !$0.kind.severity.isQuiet } + shown.filter(\.kind.severity.isQuiet)
    }

    public var ended: [AlertRecord] { records.filter { !$0.isActive } }

    public func isActive(_ kind: AlertKind) -> Bool {
        records.contains { $0.kind == kind && $0.isActive }
    }

    /// Marks `kind` as going on. A condition that returns before its next banner is due continues the
    /// previous record, so a value hovering around its limit does not fill the list.
    public mutating func activate(
        _ kind: AlertKind, since: Date, isNewAlert: Bool, condition: String, detail: String
    ) {
        if let index = records.firstIndex(where: { $0.kind == kind }), continues(records[index], since, isNewAlert) {
            records[index].endedAt = nil
            records[index].condition = condition
            records[index].detail = detail
            if isNewAlert { records[index].isDismissed = false }
            return
        }
        records.insert(AlertRecord(id: nextID, kind: kind, condition: condition, detail: detail, since: since), at: 0)
        nextID += 1
        while records.count > Self.capacity, let oldest = records.lastIndex(where: { !$0.isActive }) {
            records.remove(at: oldest)
        }
    }

    private func continues(_ record: AlertRecord, _ since: Date, _ isNewAlert: Bool) -> Bool {
        guard let endedAt = record.endedAt else { return true }
        return !isNewAlert && since.timeIntervalSince(endedAt) < Self.continuationWindow
    }

    public mutating func end(_ kind: AlertKind, at date: Date) {
        guard let index = records.firstIndex(where: { $0.kind == kind && $0.isActive }) else { return }
        records[index].endedAt = max(date, records[index].since)
    }

    public mutating func dismiss(_ kind: AlertKind) {
        guard let index = records.firstIndex(where: { $0.kind == kind && $0.isActive }) else { return }
        records[index].isDismissed = true
    }

    public mutating func removeEnded() {
        records.removeAll { !$0.isActive }
    }
}
