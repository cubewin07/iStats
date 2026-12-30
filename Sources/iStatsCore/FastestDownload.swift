import Foundation

/// The highest download speed since iStats started, for `ConnectionFitness`. In memory only (ADR 0006).
///
/// Measured on the connection in use only. The sum of all interfaces counts a VPN's traffic twice.
/// It cannot tell the internet from the local network, so a fast copy from a server at home counts too.
public struct FastestDownload: Sendable, Equatable {
    /// 10 Gbit/s, the fastest Ethernet port on a Mac. More than that is a counter that jumped.
    static let mostBytesPerSec = 10_000_000_000.0 / 8
    /// Over a shorter time, a few packets that arrive together look like a high speed.
    static let shortestInterval: TimeInterval = 0.25
    /// Longer than between any two readings, which are at most 60 seconds apart: the Mac slept or iStats was paused.
    static let longestInterval: TimeInterval = 75

    private struct Reading: Sendable, Equatable {
        let interface: String
        let totalBytes: UInt64
        let date: Date
    }

    /// Nil until something could be measured.
    public private(set) var bytesPerSecond: Double?
    private var previous: Reading?

    public init() {}

    /// Feed it every network reading, also while panels are closed.
    ///
    /// The speed comes from the totals and the time of the readings, not from `bytesInPerSec`: that also depends
    /// on how long looking up the router and Wi-Fi took, which can make one interval look too short.
    public mutating func record(_ sample: NetworkSample, at date: Date) {
        guard let name = sample.primaryInterface,
              let interface = sample.interfaces.first(where: { $0.interfaceName == name }) else {
            previous = nil
            return
        }
        let current = Reading(interface: name, totalBytes: interface.totalBytesIn, date: date)
        guard let start = previous, start.interface == name else {
            previous = current
            return
        }
        let elapsed = date.timeIntervalSince(start.date)
        // Too soon to judge: keep the start, so the next reading covers both.
        if elapsed >= 0, elapsed < Self.shortestInterval { return }
        previous = current
        // The totals never fall, except when they start again.
        guard elapsed > 0, elapsed <= Self.longestInterval, current.totalBytes >= start.totalBytes else { return }
        let speed = RateMath.bytesPerSecond(
            previous: start.totalBytes, current: current.totalBytes, elapsedSeconds: elapsed)
        guard speed <= Self.mostBytesPerSec else { return }
        bytesPerSecond = max(bytesPerSecond ?? 0, speed)
    }
}
