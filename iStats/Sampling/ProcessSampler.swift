import Foundation
import Darwin
import AppKit
import IOKit.pwr_mgt
import iStatsCore

/// Background process rusage sampler using proc_listpids, proc_pid_rusage and IOKit power assertions (ADR 0009 / Task 8.9).
/// Runs on the background queue only when demand is active; skips unprivileged processes silently.
public final class ProcessSampler: @unchecked Sendable {
    private var previousRecords: [Int32: ProcessCPURecord] = [:]
    /// Name and containing app per process. Resolving a path is the slow part and it never changes.
    private var owners: [pid_t: Owner] = [:]
    private let lock = NSLock()

    private struct Owner {
        let startTime: UInt64
        let name: String
        let appPath: String?
    }

    private static let timebaseInfo: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    public init() {}

    /// Samples current process CPU and memory utilization. Runs off the main thread.
    /// An optional pre-fetched app map can be provided from the main actor to avoid
    /// accessing NSWorkspace off-main-thread.
    public func sample(appMap: [pid_t: (name: String, bundleID: String?)]? = nil) -> ProcessSample {
        lock.lock()
        defer { lock.unlock() }

        var pids = [pid_t](repeating: 0, count: 2048)
        let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, Int32(MemoryLayout<pid_t>.stride * pids.count))
        guard bytes > 0 else {
            return ProcessSample(topCPU: [], topMemory: [], skippedCount: 0)
        }

        let count = min(pids.count, Int(bytes) / MemoryLayout<pid_t>.stride)
        let gpuTimes = GPUClientReader.gpuTimeByProcess()
        var snapshots: [RawProcessSnapshot] = []
        var skippedCount = 0
        let now = Date()

        // Lookup map of running GUI applications to get bundleIDs and friendly display names
        var effectiveAppMap: [pid_t: (name: String, bundleID: String?)] = appMap ?? [:]
        if appMap == nil && Thread.isMainThread {
            let runningApps = NSWorkspace.shared.runningApplications
            for app in runningApps {
                if let name = app.localizedName {
                    effectiveAppMap[app.processIdentifier] = (name, app.bundleIdentifier)
                }
            }
        }

        let numer = UInt64(Self.timebaseInfo.numer)
        let denom = UInt64(Self.timebaseInfo.denom)

        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0 else { continue }

            var rusage = rusage_info_v6()
            let res = withUnsafeMutablePointer(to: &rusage) { ptr in
                ptr.withMemoryRebound(to: (rusage_info_t?).self, capacity: 1) { reboundPtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V6, reboundPtr)
                }
            }

            if res == 0 {
                let owner = owner(of: pid, startTime: rusage.ri_proc_start_abstime)
                let appInfo = effectiveAppMap[pid]
                let name = owner.appPath == nil ? (appInfo?.name ?? owner.name) : owner.name
                let bundleID = appInfo?.bundleID

                let totalTicks = rusage.ri_user_time &+ rusage.ri_system_time
                // Convert 24 MHz Mach ticks to nanoseconds via mach_timebase_info
                let totalCpuNs = (denom > 0) ? (totalTicks &* numer) / denom : totalTicks
                let memBytes = rusage.ri_phys_footprint

                snapshots.append(
                    RawProcessSnapshot(
                        pid: pid,
                        name: name,
                        bundleID: bundleID,
                        totalCpuTimeNs: totalCpuNs,
                        physicalFootprintBytes: memBytes,
                        diskBytes: rusage.ri_diskio_bytesread &+ rusage.ri_diskio_byteswritten,
                        energyNanojoules: rusage.ri_energy_nj,
                        timestamp: now,
                        gpuTimeNs: gpuTimes[pid] ?? 0,
                        appPath: owner.appPath
                    )
                )
            } else {
                skippedCount += 1
            }
        }

        let alive = Set(pids.prefix(count))
        owners = owners.filter { alive.contains($0.key) }

        let (sample, newRecords) = ProcessRanking.rankProcesses(
            currentSnapshots: snapshots,
            previousRecords: previousRecords,
            limit: 5,
            groupChildren: true,
            skippedCount: skippedCount
        )
        self.previousRecords = newRecords
        return ProcessSample(
            topCPU: sample.topCPU,
            topMemory: sample.topMemory,
            topDisk: sample.topDisk,
            topEnergy: sample.topEnergy,
            sleepBlockers: sleepBlockers(appMap: effectiveAppMap),
            skippedCount: sample.skippedCount,
            topGPU: sample.topGPU
        )
    }

    private func owner(of pid: pid_t, startTime: UInt64) -> Owner {
        if let known = owners[pid], known.startTime == startTime { return known }

        let path = Self.executablePath(of: pid)
        var appPath = path.flatMap(ProcessRanking.outermostApp(inPath:))
        if appPath == nil, let path, path.contains("/com.apple.WebKit."), let responsible = Self.responsiblePID(for: pid) {
            // Web content runs in a shared framework helper; count it towards the browser that owns it.
            appPath = Self.executablePath(of: responsible).flatMap(ProcessRanking.outermostApp(inPath:))
        }

        let name: String
        if let appPath {
            let localized = FileManager.default.displayName(atPath: appPath)
            name = localized.hasSuffix(".app") ? String(localized.dropLast(4)) : localized
        } else {
            name = path.map { ($0 as NSString).lastPathComponent } ?? Self.kernelName(pid) ?? "Process \(pid)"
        }
        let owner = Owner(startTime: startTime, name: name, appPath: appPath)
        owners[pid] = owner
        return owner
    }

    private static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The app macOS holds responsible for a helper. Not in the public SDK, so it is looked up at run time.
    private static func responsiblePID(for pid: pid_t) -> pid_t? {
        typealias Function = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        let result = unsafeBitCast(symbol, to: Function.self)(pid)
        return result > 0 && result != pid ? result : nil
    }

    /// Short command name from the process table, which also covers root daemons that `proc_name` cannot read.
    private static func kernelName(_ pid: pid_t) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return name.isEmpty ? nil : name
    }

    /// Apps holding a sleep-preventing power assertion (public IOKit API, same data as `pmset -g assertions`).
    private func sleepBlockers(appMap: [pid_t: (name: String, bundleID: String?)]) -> [SleepBlocker] {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
              let byProcess = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else {
            return []
        }
        var result: [SleepBlocker] = []
        for (number, assertions) in byProcess {
            let pid = number.int32Value
            // One row per process; a system assertion outranks a display one.
            let held = assertions.compactMap { assertion -> (kind: SleepBlocker.Kind, reason: String)? in
                guard let type = assertion[kIOPMAssertionTypeKey] as? String,
                      let kind = SleepBlocker.Kind(assertionType: type) else { return nil }
                return (kind, assertion[kIOPMAssertionNameKey] as? String ?? type)
            }.min { $0.kind < $1.kind }
            guard let held else { continue }
            result.append(SleepBlocker(pid: pid, name: owners[pid]?.name ?? appMap[pid]?.name ?? Self.kernelName(pid) ?? "Process \(pid)", reason: held.reason, kind: held.kind))
        }
        return result.sorted { ($0.kind, $0.name) < ($1.kind, $1.name) }
    }
}
