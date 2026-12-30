import Foundation

/// The stretch of time in the battery picture. Now keeps its place, a little left of the middle: 7:00 to 23:30 at 14:32
/// on the boards. So the forecast always has the same room, however long iStats has been running.
public struct ChargeWindow: Equatable, Sendable {
    public static let hours = 16.5
    /// At least this much of the past.
    static let pastHours = 7.5

    public let start: Date
    public var end: Date { start.addingTimeInterval(Self.hours * 3600) }

    /// Starts on a full or half hour, so its label is a round time and moves twice an hour.
    public init(now: Date, timeZone: TimeZone = .current) {
        let shift = Double(timeZone.secondsFromGMT(for: now))
        let local = now.timeIntervalSince1970 + shift - Self.pastHours * 3600
        start = Date(timeIntervalSince1970: (local / 1800).rounded(.down) * 1800 - shift)
    }

    /// 0 at the start, 1 at the end. Outside of both for other times.
    public func share(of date: Date) -> Double { date.timeIntervalSince(start) / (Self.hours * 3600) }

    public func date(atShare share: Double) -> Date { start.addingTimeInterval(min(1, max(0, share)) * Self.hours * 3600) }
}

/// How the charge goes on after now, for the dotted line.
public enum ChargeAhead: Equatable, Sendable {
    case unknown
    case empties(at: Date)
    case fills(at: Date)
    /// Full, or macOS is holding the charge.
    case stays

    /// Charging gets slower towards the end. Shares of the time and of the missing charge (`part4.js`, 14:32 to 15:44).
    static let fillingCurve = (time1: 0.431, charge1: 0.682, time2: 0.639, charge2: 0.932)

    /// The expected charge at a later moment. Nil for the past, which was measured, and if nobody can tell.
    public func charge(at date: Date, now: Date, charge: Double) -> Double? {
        let elapsed = date.timeIntervalSince(now)
        guard elapsed >= 0 else { return nil }
        switch self {
        case .unknown: return nil
        case .stays: return charge
        case .empties(let end):
            let total = end.timeIntervalSince(now)
            return total > 0 ? max(0, charge * (1 - elapsed / total)) : 0
        case .fills(let end):
            let total = end.timeIntervalSince(now)
            guard elapsed < total else { return 100 }
            func cubic(_ t: Double, _ a: Double, _ b: Double) -> Double {
                3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t
            }
            let curve = Self.fillingCurve
            var (low, high) = (0.0, 1.0)
            for _ in 0..<30 {
                let middle = (low + high) / 2
                if cubic(middle, curve.time1, curve.time2) < elapsed / total { low = middle } else { high = middle }
            }
            return charge + (100 - charge) * cubic(low, curve.charge1, curve.charge2)
        }
    }

    /// The line from now to the end of `window`, in shares of its width and in percent: straight pieces, or one bend.
    public func bend(now: Date, charge: Double, in window: ChargeWindow) -> LiveChartMath.CubicSegment? {
        guard case .fills(let end) = self, end > now else { return nil }
        let (from, to, curve) = (window.share(of: now), window.share(of: end), Self.fillingCurve)
        func point(_ time: Double, _ part: Double) -> LiveChartMath.Point2D {
            .init(x: from + (to - from) * time, y: charge + (100 - charge) * part)
        }
        return .init(start: point(0, 0), control1: point(curve.time1, curve.charge1), control2: point(curve.time2, curve.charge2), end: point(1, 1))
    }
}
