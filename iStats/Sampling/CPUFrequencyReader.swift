import Foundation
import IOKit
import iStatsCore

/// Performance-cluster clock on Apple Silicon, from IOReport residency counters.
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
        let frequenciesKHz: [UInt32]
    }

    private let lock = NSLock()
    private lazy var session: Session? = Self.makeSession()
    private var previous: CFDictionary?
    private var latest: UInt64?
    private var readAt: Date?
    /// One IOReport sample costs about 3 ms of CPU time however few channels it covers.
    private static let minimumInterval: TimeInterval = 6

    /// Mean performance-core clock over the last few seconds. Nil until a second sample exists.
    func performanceHz(at now: Date = Date()) -> UInt64? {
        lock.lock()
        defer { lock.unlock() }
        // The second sample comes right away, so the first value does not take 6 seconds.
        if latest != nil, let readAt, now.timeIntervalSince(readAt) < Self.minimumInterval { return latest }
        readAt = now
        latest = readClock() ?? latest
        return latest
    }

    private func readClock() -> UInt64? {
        guard let session,
              let current = session.samples(session.subscription, session.channels, nil)?.takeRetainedValue() else {
            return nil
        }
        defer { previous = current }
        guard let previous,
              let delta = session.delta(previous, current, nil)?.takeRetainedValue() as? [String: Any],
              let channels = delta["IOReportChannels"] as? [NSDictionary] else {
            return nil
        }

        var readings: [UInt64] = []
        for channel in channels {
            let channel = channel as CFDictionary
            let residencies = (0..<session.stateCount(channel)).map { session.residency(channel, $0) }
            if let hz = ClusterFrequency.averageHz(residencies: residencies, frequenciesKHz: session.frequenciesKHz) {
                readings.append(hz)
            }
        }
        return readings.max()
    }

    private static func makeSession() -> Session? {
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
              let frequencies = performanceFrequencies(),
              let channels = copy("CPU Stats" as CFString, "CPU Complex Performance States" as CFString, 0, 0, 0)?.takeRetainedValue() else {
            return nil
        }
        // Sampling cost grows with the number of channels, so only the performance clusters are kept.
        // "PCPU", "PCPU1": one per cluster. "PCPM" channels track the power manager instead.
        let all = (channels as NSMutableDictionary)["IOReportChannels"] as? [NSDictionary] ?? []
        let clusters = all.filter { (name($0 as CFDictionary)?.takeUnretainedValue() as String?)?.hasPrefix("PCPU") == true }
        guard !clusters.isEmpty else { return nil }
        (channels as NSMutableDictionary)["IOReportChannels"] = clusters

        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let subscription = subscribe(nil, channels, &subscribed, 0, nil) else { return nil }
        return Session(
            subscription: subscription, channels: channels, samples: samples, delta: delta,
            stateCount: stateCount, residency: residency, frequenciesKHz: frequencies
        )
    }

    /// The performance cluster's clock table from the power manager's device tree node.
    private static func performanceFrequencies() -> [UInt32]? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/arm-io/pmgr")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, "voltage-states5-sram" as CFString, nil, 0)?
            .takeRetainedValue() as? Data else { return nil }
        // Pairs of (clock, voltage). Older chips store the clock in Hz, newer ones in kHz.
        let clocks = stride(from: 0, to: data.count - 7, by: 8).map { offset in
            data.subdata(in: offset..<offset + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        }
        guard let fastest = clocks.max(), fastest > 0 else { return nil }
        return fastest > 100_000_000 ? clocks.map { $0 / 1_000 } : clocks
    }
}
