import Foundation

/// Internal record of a process's CPU consumption at a specific timestamp.
public struct ProcessCPURecord: Sendable, Equatable {
    public let totalCpuTimeNs: UInt64
    public let diskBytes: UInt64
    public let energyNanojoules: UInt64
    public let gpuTimeNs: UInt64
    public let timestamp: Date

    public init(totalCpuTimeNs: UInt64, diskBytes: UInt64 = 0, energyNanojoules: UInt64 = 0, gpuTimeNs: UInt64 = 0, timestamp: Date) {
        self.totalCpuTimeNs = totalCpuTimeNs
        self.diskBytes = diskBytes
        self.energyNanojoules = energyNanojoules
        self.gpuTimeNs = gpuTimeNs
        self.timestamp = timestamp
    }
}

/// Raw unsorted process measurement taken from background libproc.
public struct RawProcessSnapshot: Sendable, Equatable {
    public let pid: Int32
    public let name: String
    public let bundleID: String?
    public let totalCpuTimeNs: UInt64
    public let physicalFootprintBytes: UInt64
    /// Cumulative disk bytes read plus written.
    public let diskBytes: UInt64
    /// Cumulative energy in nanojoules; 0 where the kernel does not report it.
    public let energyNanojoules: UInt64
    /// Cumulative GPU time in nanoseconds.
    public let gpuTimeNs: UInt64
    public let timestamp: Date
    /// Path of the outermost app bundle that contains the executable.
    public let appPath: String?

    public init(
        pid: Int32,
        name: String,
        bundleID: String? = nil,
        totalCpuTimeNs: UInt64,
        physicalFootprintBytes: UInt64,
        diskBytes: UInt64 = 0,
        energyNanojoules: UInt64 = 0,
        timestamp: Date = Date(),
        gpuTimeNs: UInt64 = 0,
        appPath: String? = nil
    ) {
        self.appPath = appPath
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
        self.totalCpuTimeNs = totalCpuTimeNs
        self.physicalFootprintBytes = physicalFootprintBytes
        self.diskBytes = diskBytes
        self.energyNanojoules = energyNanojoules
        self.timestamp = timestamp
        self.gpuTimeNs = gpuTimeNs
    }
}

/// Sorting criterion for process rankings.
public enum ProcessSortCriterion: Sendable {
    case cpu
    case memory
    case disk
    case energy
    case gpu
}

/// Pure mathematical calculation and ranking of top processes (ADR 0009 / Task 8.9).
public enum ProcessRanking {

    /// Pure calculation of CPU percentage and top N rankings from raw process snapshots.
    public static func rankProcesses(
        currentSnapshots: [RawProcessSnapshot],
        previousRecords: [Int32: ProcessCPURecord],
        limit: Int = 5,
        groupChildren: Bool = true,
        skippedCount: Int = 0
    ) -> (sample: ProcessSample, newRecords: [Int32: ProcessCPURecord]) {
        var newRecords: [Int32: ProcessCPURecord] = [:]
        var items: [ProcessInfoItem] = []

        for snap in currentSnapshots {
            newRecords[snap.pid] = ProcessCPURecord(
                totalCpuTimeNs: snap.totalCpuTimeNs,
                diskBytes: snap.diskBytes,
                energyNanojoules: snap.energyNanojoules,
                gpuTimeNs: snap.gpuTimeNs,
                timestamp: snap.timestamp
            )

            var diskRate = 0.0
            var watts = 0.0
            var gpu = 0.0
            if let prev = previousRecords[snap.pid] {
                let elapsed = snap.timestamp.timeIntervalSince(prev.timestamp)
                diskRate = RateMath.bytesPerSecond(previous: prev.diskBytes, current: snap.diskBytes, elapsedSeconds: elapsed)
                watts = RateMath.bytesPerSecond(previous: prev.energyNanojoules, current: snap.energyNanojoules, elapsedSeconds: elapsed) / 1_000_000_000.0
                // Nanoseconds per second over 10 million is a percentage. A closed client can lower the total.
                gpu = min(100, RateMath.bytesPerSecond(previous: prev.gpuTimeNs, current: snap.gpuTimeNs, elapsedSeconds: elapsed) / 10_000_000)
            }

            let cpuPercent: Double
            if let prev = previousRecords[snap.pid] {
                let deltaWallSec = snap.timestamp.timeIntervalSince(prev.timestamp)
                if deltaWallSec > 0 && snap.totalCpuTimeNs >= prev.totalCpuTimeNs {
                    let deltaCpuNs = snap.totalCpuTimeNs - prev.totalCpuTimeNs
                    let deltaWallNs = deltaWallSec * 1_000_000_000.0
                    // RateMath semantics: percentage = (deltaCpuNs / deltaWallNs) * 100.0
                    cpuPercent = max(0.0, (Double(deltaCpuNs) / deltaWallNs) * 100.0)
                } else {
                    // Counter reset or PID reuse -> 0.0, never negative
                    cpuPercent = 0.0
                }
            } else {
                // New PID seen for first time -> 0.0
                cpuPercent = 0.0
            }

            items.append(
                ProcessInfoItem(
                    pid: snap.pid,
                    name: snap.name,
                    bundleID: snap.bundleID,
                    cpuPercent: cpuPercent,
                    memoryBytes: snap.physicalFootprintBytes,
                    diskBytesPerSec: diskRate,
                    energyWatts: watts,
                    gpuPercent: gpu,
                    appPath: snap.appPath
                )
            )
        }

        let processedItems = groupChildren ? grouped(items) : items

        let topCPU = topN(items: processedItems, by: .cpu, limit: limit)
        let topMemory = topN(items: processedItems, by: .memory, limit: limit)

        let topDisk = topN(items: processedItems.filter { $0.diskBytesPerSec > 0 }, by: .disk, limit: limit)
        let topEnergy = topN(items: processedItems.filter { $0.energyWatts > 0 }, by: .energy, limit: limit)

        let topGPU = topN(items: processedItems.filter { $0.gpuPercent >= 0.5 }, by: .gpu, limit: limit)

        return (
            ProcessSample(topCPU: topCPU, topMemory: topMemory, topDisk: topDisk, topEnergy: topEnergy, skippedCount: skippedCount, topGPU: topGPU),
            newRecords
        )
    }

    /// Folds helpers and XPC children into their parent app when they live inside the same app
    /// bundle, or share a bundle ID when the path is unknown.
    private static func grouped(_ items: [ProcessInfoItem]) -> [ProcessInfoItem] {
        var apps: [String: ProcessInfoItem] = [:]
        var rest: [ProcessInfoItem] = []
        for item in items {
            guard let key = item.appPath ?? item.bundleID, !key.isEmpty else {
                rest.append(item)
                continue
            }
            guard let existing = apps[key] else {
                apps[key] = item
                continue
            }
            apps[key] = ProcessInfoItem(
                pid: min(existing.pid, item.pid),
                name: existing.name,
                bundleID: existing.bundleID ?? item.bundleID,
                cpuPercent: existing.cpuPercent + item.cpuPercent,
                memoryBytes: existing.memoryBytes + item.memoryBytes,
                diskBytesPerSec: existing.diskBytesPerSec + item.diskBytesPerSec,
                energyWatts: existing.energyWatts + item.energyWatts,
                gpuPercent: min(100, existing.gpuPercent + item.gpuPercent),
                appPath: existing.appPath ?? item.appPath
            )
        }
        return Array(apps.values) + rest
    }

    /// The outermost `.app` bundle in an executable path: helpers nested in an app belong to that app.
    public static func outermostApp(inPath path: String) -> String? {
        var kept: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: false) {
            kept.append(part)
            if part.count > 4, part.hasSuffix(".app") { return kept.joined(separator: "/") }
        }
        return nil
    }

    /// Sorts and takes the top N items by the specified criterion.
    public static func topN(
        items: [ProcessInfoItem],
        by criterion: ProcessSortCriterion,
        limit: Int = 5
    ) -> [ProcessInfoItem] {
        let sorted = items.sorted { a, b in
            switch criterion {
            case .cpu:
                if a.cpuPercent != b.cpuPercent {
                    return a.cpuPercent > b.cpuPercent
                }
                return a.pid < b.pid // deterministic tie breaker
            case .memory:
                if a.memoryBytes != b.memoryBytes {
                    return a.memoryBytes > b.memoryBytes
                }
                return a.pid < b.pid // deterministic tie breaker
            case .disk:
                if a.diskBytesPerSec != b.diskBytesPerSec {
                    return a.diskBytesPerSec > b.diskBytesPerSec
                }
                return a.pid < b.pid
            case .gpu:
                if a.gpuPercent != b.gpuPercent {
                    return a.gpuPercent > b.gpuPercent
                }
                return a.pid < b.pid
            case .energy:
                if a.energyWatts != b.energyWatts {
                    return a.energyWatts > b.energyWatts
                }
                return a.pid < b.pid
            }
        }
        return Array(sorted.prefix(max(0, limit)))
    }
}

