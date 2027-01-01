import Foundation
import IOKit
import iStatsCore

/// Clock of the performance and efficiency clusters on Apple Silicon, from IOReport residency counters.
///
/// IOReport is a private library, so every symbol is looked up at run time and any
/// missing piece leaves the reading unavailable. No privileges are needed.
final class CPUFrequencyReader: @unchecked Sendable {
    static let shared = CPUFrequencyReader()

    private typealias CopyInGroup = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias Subscribe = @convention(c) (UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> OpaquePointer?
    private typealias Samples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Delta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Name = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias StateCount = @convention(c) (CFDictionary) -> Int32
    private typealias Residency = @convention(c) (CFDictionary, Int32) -> Int64

    private struct Session {
        let subscription: OpaquePointer
        let channels: CFMutableDictionary
        let samples: Samples
        let delta: Delta
        let stateCount: StateCount
        let residency: Residency
        let name: Name
        let tables: [Cluster: [UInt32]]
    }

    /// The raw value starts the names of its IOReport channels, one per cluster: "PCPU", "PCPU1".
    /// "PCPM" and "ECPM" channels track the power manager instead.
    private enum Cluster: String, CaseIterable {
        case performance = "PCPU"
        case efficiency = "ECPU"

        /// Its clock table in the power manager's device tree node.
        var table: String { self == .performance ? "voltage-states5-sram" : "voltage-states1-sram" }
        var title: String { self == .performance ? "performance clock" : "efficiency clock" }
    }

    private let lock = NSLock()
    private lazy var session: Session? = Self.makeSession()
    private var previous: CFDictionary?
    private var latest: [Cluster: UInt64] = [:]
    private var readAt: Date?
    /// One IOReport sample costs about 3 ms of CPU time however few channels it covers.
    private static let minimumInterval: TimeInterval = 6
    private static let shortestWindow: TimeInterval = 0.4

    /// Mean performance-core clock over the last few seconds. Nil until a second sample exists.
    func performanceHz(at now: Date = Date()) -> UInt64? { hz(of: .performance, at: now) }

    /// The same for the efficiency cores, from the same IOReport sample.
    func efficiencyHz(at now: Date = Date()) -> UInt64? { hz(of: .efficiency, at: now) }

    private func hz(of cluster: Cluster, at now: Date) -> UInt64? {
        lock.lock()
        defer { lock.unlock() }
        // Until every cluster has a value, the next tick samples again instead of after 6 seconds.
        // The two clusters are asked one after the other; the second must not cut the time short.
        let isComplete = latest.count == session?.tables.count
        if let readAt, now.timeIntervalSince(readAt) < (isComplete ? Self.minimumInterval : Self.shortestWindow) {
            return latest[cluster]
        }
        readAt = now
        // A cluster that did not run keeps its last clock.
        latest.merge(readClocks()) { $1 }
        return latest[cluster]
    }

    private func readClocks() -> [Cluster: UInt64] {
        guard let session,
              let current = session.samples(session.subscription, session.channels, nil)?.takeRetainedValue() else {
            return [:]
        }
        defer { previous = current }
        guard let previous,
              let delta = session.delta(previous, current, nil)?.takeRetainedValue() as? [String: Any],
              let channels = delta["IOReportChannels"] as? [NSDictionary] else {
            return [:]
        }

        var readings: [Cluster: UInt64] = [:]
        for channel in channels {
            let channel = channel as CFDictionary
            guard let cluster = Self.cluster(of: channel, name: session.name), let table = session.tables[cluster] else { continue }
            let residencies = (0..<session.stateCount(channel)).map { session.residency(channel, $0) }
            if let hz = ClusterFrequency.averageHz(residencies: residencies, frequenciesKHz: table) {
                readings[cluster] = max(hz, readings[cluster] ?? 0)
            }
        }
        return readings
    }

    private static func cluster(of channel: CFDictionary, name: Name) -> Cluster? {
        guard let name = name(channel)?.takeUnretainedValue() as String? else { return nil }
        return Cluster.allCases.first { name.hasPrefix($0.rawValue) }
    }

    private static func makeSession() -> Session? {
        let session = openSession()
        for cluster in Cluster.allCases {
            let reason = session == nil ? "IOReport or the clock tables cannot be read" : "this Mac has no such cluster or clock table"
            MissingReadingLog.shared.report(cluster.title, missing: session?.tables[cluster] == nil ? reason : nil)
        }
        return session
    }

    private static func openSession() -> Session? {
        guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func symbol<T>(_ name: String, _: T.Type) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let copy = symbol("IOReportCopyChannelsInGroup", CopyInGroup.self),
              let subscribe = symbol("IOReportCreateSubscription", Subscribe.self),
              let samples = symbol("IOReportCreateSamples", Samples.self),
              let delta = symbol("IOReportCreateSamplesDelta", Delta.self),
              let name = symbol("IOReportChannelGetChannelName", Name.self),
              let stateCount = symbol("IOReportStateGetCount", StateCount.self),
              let residency = symbol("IOReportStateGetResidency", Residency.self),
              let channels = copy("CPU Stats" as CFString, "CPU Complex Performance States" as CFString, 0, 0, 0)?.takeRetainedValue() else {
            return nil
        }
        // Sampling cost grows with the number of channels, so only clusters with a clock table are kept.
        var tables: [Cluster: [UInt32]] = [:]
        for cluster in Cluster.allCases { tables[cluster] = frequencies(in: cluster.table) }
        let all = (channels as NSMutableDictionary)["IOReportChannels"] as? [NSDictionary] ?? []
        let found = all.map { ($0, cluster(of: $0 as CFDictionary, name: name)) }
        let clusters = found.filter { $0.1.map { tables[$0] != nil } ?? false }.map(\.0)
        tables = tables.filter { table in found.contains { $0.1 == table.key } }
        guard !clusters.isEmpty else { return nil }
        (channels as NSMutableDictionary)["IOReportChannels"] = clusters

        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let subscription = subscribe(nil, channels, &subscribed, 0, nil) else { return nil }
        return Session(
            subscription: subscription, channels: channels, samples: samples, delta: delta,
            stateCount: stateCount, residency: residency, name: name, tables: tables
        )
    }

    private static func frequencies(in table: String) -> [UInt32]? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/arm-io/pmgr")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, table as CFString, nil, 0)?
            .takeRetainedValue() as? Data else { return nil }
        // Pairs of (clock, voltage). Older chips store the clock in Hz, newer ones in kHz.
        let clocks = stride(from: 0, to: data.count - 7, by: 8).map { offset in
            data.subdata(in: offset..<offset + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        }
        guard let fastest = clocks.max(), fastest > 0 else { return nil }
        return fastest > 100_000_000 ? clocks.map { $0 / 1_000 } : clocks
    }
}
