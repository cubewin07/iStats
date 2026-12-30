import Foundation

/// One charger from when it was plugged in until it was unplugged. Kept in memory only (ADR 0006),
/// so it is deliberately not `Codable`.
public struct ChargerSession: Sendable, Equatable {
    /// Nil when the charger was already there at the first reading.
    public let pluggedInAt: Date?
    /// Nil while it is connected.
    public internal(set) var unpluggedAt: Date?
    /// The latest value of everything that identifies the charger; its power flow is as last read.
    public internal(set) var charger: ChargerReading
    /// The most that arrived at one reading.
    public internal(set) var highestWatts: Double?
    var firstCharge: Double?
    var latestCharge: Double?

    /// Percentage points gained so far, never below zero. Nil without a battery reading.
    public var chargeAdded: Double? {
        guard let firstCharge, let latestCharge else { return nil }
        return max(0, latestCharge - firstCharge)
    }
}

/// Follows the charger from reading to reading.
///
/// Times are those of the readings, so they are as exact as the readings are frequent.
/// A charger that was unplugged and returned between two readings looks as if it had stayed.
public struct ChargerSessionTracker: Sendable, Equatable {
    /// The connected charger.
    public private(set) var current: ChargerSession?
    /// The one before it, or the last one when none is connected.
    public private(set) var last: ChargerSession?
    private var hasReading = false

    public init() {}

    /// Follows one reading. One that cannot tell whether a charger is connected changes nothing.
    public mutating func record(_ sample: PowerSample, at date: Date) {
        if let charger = sample.charger {
            connected(charger, charge: sample.charge, at: date)
        } else if sample.state == .discharging {
            end(at: date)
            hasReading = true
        }
    }

    private mutating func connected(_ charger: ChargerReading, charge: Double?, at date: Date) {
        if let known = current, Self.isAnother(charger, than: known.charger) {
            end(at: date)
        }
        var session = current ?? ChargerSession(pluggedInAt: hasReading ? date : nil, charger: charger)
        session.charger = charger.identified(by: session.charger)
        session.highestWatts = [session.highestWatts, charger.arrivingWatts].compactMap { $0 }.max()
        if let charge {
            session.firstCharge = session.firstCharge ?? charge
            session.latestCharge = charge
        }
        current = session
        hasReading = true
    }

    private mutating func end(at date: Date) {
        guard var session = current else { return }
        session.unpluggedAt = date
        last = session
        current = nil
    }

    /// Only values both readings have are compared: details often arrive a moment after the plug.
    private static func isAnother(_ new: ChargerReading, than old: ChargerReading) -> Bool {
        func differs<T: Equatable>(_ path: KeyPath<ChargerReading, T?>) -> Bool {
            guard let new = new[keyPath: path], let old = old[keyPath: path] else { return false }
            return new != old
        }
        return differs(\.sizeWatts) || differs(\.name) || differs(\.isWireless)
    }
}

private extension ChargerReading {
    /// Keeps a size or name that this reading lacks but an earlier one had.
    func identified(by earlier: ChargerReading) -> ChargerReading {
        ChargerReading(
            sizeWatts: sizeWatts ?? earlier.sizeWatts, name: name ?? earlier.name,
            isWireless: isWireless ?? earlier.isWireless,
            agreedVolts: agreedVolts, agreedAmps: agreedAmps, offers: offers,
            arrivingWatts: arrivingWatts, arrivingVolts: arrivingVolts, arrivingAmps: arrivingAmps,
            macWatts: macWatts, batteryWatts: batteryWatts
        )
    }
}
