import Foundation

/// Whether the connected charger keeps up with the Mac.
public enum ChargerVerdict: Sendable, Equatable {
    /// Why the charger has power to spare.
    public enum Reason: Sendable, Equatable {
        case full
        /// macOS is holding the charge, for example at 80%.
        case onHold
    }

    case strongEnough
    case plenty(Reason)
    /// The battery has been helping for at least a minute.
    case tooWeak
    /// The battery is helping, but not for long enough to blame the charger.
    case notYet
    /// The readings do not say.
    case unknown

    public var title: String? {
        switch self {
        case .strongEnough: return "Strong enough"
        case .plenty: return "Plenty"
        case .tooWeak: return "Too weak"
        case .notYet, .unknown: return nil
        }
    }

    public var sentence: String? {
        switch self {
        case .strongEnough: return "It runs the Mac and charges the battery."
        case .plenty(.full): return "The battery is full, so the charger only runs the Mac."
        case .plenty(.onHold): return "Charging is on hold, so the charger only runs the Mac."
        case .tooWeak: return "The battery is helping."
        case .notYet, .unknown: return nil
        }
    }

    /// Amber, with an icon.
    public var needsAttention: Bool { self == .tooWeak }
}

/// Follows the readings, because a short peak that the battery covers says nothing about the charger.
///
/// Feed it every power reading, also while panels are closed.
public struct ChargerVerdictTracker: Sendable, Equatable {
    /// `design.md` §8.
    public static let secondsUntilTooWeak: TimeInterval = 60
    /// Less than this out of the battery is measuring error. A guess: no weak charger has been measured yet.
    public static let helpingWatts = 1.0
    /// The same limit as `PowerStateVariant`, for a Mac that reports the current but no voltage.
    static let helpingMilliamps = 200.0
    /// After a longer silence, such as sleep, nobody knows whether the battery kept helping. With the display
    /// asleep a reading comes every 30 seconds, and one may be lost.
    static let longestSilence: TimeInterval = 75

    /// Nil without a charger, and on a Mac without a battery.
    public private(set) var verdict: ChargerVerdict?
    private var helpingSince: Date?
    private var latest: Date?
    private var sessions = ChargerSessionTracker()

    public init() {}

    public mutating func record(_ sample: PowerSample, at date: Date) {
        let plugged = sessions.current?.pluggedInAt
        sessions.record(sample, at: date)
        let silence = latest.map { date.timeIntervalSince($0) } ?? 0
        // Another charger, a long silence and a clock that was set back all end what was known.
        if sessions.current?.pluggedInAt != plugged || silence > Self.longestSilence || silence < 0 {
            helpingSince = nil
        }
        latest = date

        guard sample.hasBattery, let charger = sample.charger else {
            helpingSince = nil
            // Without details the charger may still be there: only a Mac that runs on its battery surely has none.
            verdict = sample.hasBattery && sample.state != .discharging ? .unknown : nil
            return
        }
        guard Self.isHelping(sample, charger) else {
            helpingSince = nil
            verdict = Self.verdict(sample, charger)
            return
        }
        let since = helpingSince ?? date
        helpingSince = since
        verdict = date.timeIntervalSince(since) >= Self.secondsUntilTooWeak ? .tooWeak : .notYet
    }

    private static func isHelping(_ sample: PowerSample, _ charger: ChargerReading) -> Bool {
        if let watts = charger.batteryWatts, watts.isFinite { return watts <= -helpingWatts }
        if let milliamps = sample.amperageMilliAmps, milliamps.isFinite { return milliamps < -helpingMilliamps }
        return false
    }

    /// While the battery does not help.
    private static func verdict(_ sample: PowerSample, _ charger: ChargerReading) -> ChargerVerdict {
        switch sample.state {
        case .charging: return .strongEnough
        case .charged: return .plenty(.full)
        case .acConnected:
            guard let charge = sample.charge, charge.isFinite else { return .unknown }
            // The same limit as `PowerStateVariant`.
            return .plenty(charge >= 99 ? .full : .onHold)
        case .discharging, .unknown, nil:
            guard let watts = charger.batteryWatts, watts.isFinite, watts >= helpingWatts else { return .unknown }
            return .strongEnough
        }
    }
}
