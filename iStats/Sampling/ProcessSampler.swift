import Foundation
import Darwin
import AppKit
import IOKit.pwr_mgt
import iStatsCore

/// Background process rusage sampler using proc_listpids, proc_pid_rusage and IOKit power assertions (ADR 0009 / Task 8.9).
/// Runs on the background queue only when demand is active; skips unprivileged processes silently.
public final class ProcessSampler: @unchecked Sendable {
    private var previousRecords: [Int32: ProcessCPURecord] = [:]
    private let lock = NSLock()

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
                let name: String
                let bundleID: String?

                if let appInfo = effectiveAppMap[pid] {
                    name = appInfo.name
                    bundleID = appInfo.bundleID
                } else {
                    var nameBuf = [CChar](repeating: 0, count: 256)
                    let nameLen = proc_name(pid, &nameBuf, UInt32(nameBuf.count))
                    var resolvedName = ""
                    if nameLen > 0 {
                        resolvedName = String(decoding: nameBuf.prefix(Int(nameLen)).map { UInt8(bitPattern: $0) }, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    }

                    // If proc_name was empty or truncated at MAXCOMLEN (15 characters),
                    // retrieve the full binary name via proc_pidpath
                    if resolvedName.isEmpty || resolvedName.count >= 15 {
                        var pathBuf = [CChar](repeating: 0, count: 4096)
                        let pathLen = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
                        if pathLen > 0 {
                            let fullPath = String(decoding: pathBuf.prefix(Int(pathLen)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                            let baseName = (fullPath as NSString).lastPathComponent
                            if !baseName.isEmpty {
                                resolvedName = baseName
                            }
                        }
                    }

                    name = resolvedName.isEmpty ? "Process \(pid)" : resolvedName
                    bundleID = nil
                }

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
                        gpuTimeNs: gpuTimes[pid] ?? 0
                    )
                )
            } else {
                skippedCount += 1
            }
        }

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
            sleepBlockers: Self.sleepBlockers(appMap: effectiveAppMap),
            skippedCount: sample.skippedCount,
            topGPU: sample.topGPU
        )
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
    private static func sleepBlockers(appMap: [pid_t: (name: String, bundleID: String?)]) -> [SleepBlocker] {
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
            var name = appMap[pid]?.name
            if name == nil {
                var buffer = [CChar](repeating: 0, count: 256)
                let length = proc_name(pid, &buffer, UInt32(buffer.count))
                if length > 0 {
                    name = String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                }
            }
            result.append(SleepBlocker(pid: pid, name: name ?? kernelName(pid) ?? "Process \(pid)", reason: held.reason, kind: held.kind))
        }
        return result.sorted { ($0.kind, $0.name) < ($1.kind, $1.name) }
    }
}
