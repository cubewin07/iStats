import Foundation

/// Internal record of a process's CPU consumption at a specific timestamp.
public struct ProcessCPURecord: Sendable, Equatable {
    public let totalCpuTimeNs: UInt64
    public let diskReadBytes: UInt64
    public let diskWriteBytes: UInt64
    public let energyNanojoules: UInt64
    public let gpuTimeNs: UInt64
    /// See `RawProcessSnapshot.startTime`.
    public let startTime: UInt64
    public let timestamp: Date

    public init(
        totalCpuTimeNs: UInt64,
        diskReadBytes: UInt64 = 0,
        diskWriteBytes: UInt64 = 0,
        energyNanojoules: UInt64 = 0,
        gpuTimeNs: UInt64 = 0,
        startTime: UInt64 = 0,
        timestamp: Date
    ) {
        self.totalCpuTimeNs = totalCpuTimeNs
        self.diskReadBytes = diskReadBytes
        self.diskWriteBytes = diskWriteBytes
        self.startTime = startTime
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
    /// Cumulative disk bytes read.
    public let diskReadBytes: UInt64
    /// Cumulative disk bytes written.
    public let diskWriteBytes: UInt64
    /// Cumulative energy in nanojoules; 0 where the kernel does not report it.
    public let energyNanojoules: UInt64
    /// Cumulative GPU time in nanoseconds.
    public let gpuTimeNs: UInt64
    public let timestamp: Date
    /// Path of the outermost app bundle that contains the executable.
    public let appPath: String?
    /// Name of the executable. `name` is the app's name for every process inside an app.
    public let processName: String
    /// Kernel start time. With the process ID it identifies a process, because IDs are reused.
    public let startTime: UInt64
    public let startDate: Date?
    public let owner: AppUsage.Owner
    /// Whether this is the app's own executable, not a helper.
    public let isMainProcess: Bool

    public init(
        pid: Int32,
        name: String,
        bundleID: String? = nil,
        totalCpuTimeNs: UInt64,
        physicalFootprintBytes: UInt64,
        diskReadBytes: UInt64 = 0,
        diskWriteBytes: UInt64 = 0,
        energyNanojoules: UInt64 = 0,
        timestamp: Date = Date(),
        gpuTimeNs: UInt64 = 0,
        appPath: String? = nil,
        processName: String? = nil,
        startTime: UInt64 = 0,
        startDate: Date? = nil,
        owner: AppUsage.Owner = .user,
        isMainProcess: Bool = false
    ) {
        self.processName = processName ?? name
        self.startTime = startTime
        self.startDate = startDate
        self.owner = owner
        self.isMainProcess = isMainProcess
        self.appPath = appPath
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
        self.totalCpuTimeNs = totalCpuTimeNs
        self.physicalFootprintBytes = physicalFootprintBytes
        self.diskReadBytes = diskReadBytes
        self.diskWriteBytes = diskWriteBytes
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
        for snap in currentSnapshots {
            newRecords[snap.pid] = ProcessCPURecord(
                totalCpuTimeNs: snap.totalCpuTimeNs,
                diskReadBytes: snap.diskReadBytes,
                diskWriteBytes: snap.diskWriteBytes,
                energyNanojoules: snap.energyNanojoules,
                gpuTimeNs: snap.gpuTimeNs,
                startTime: snap.startTime,
                timestamp: snap.timestamp
            )
        }

        let apps = appUsage(currentSnapshots: currentSnapshots, previousRecords: previousRecords)
        let rows = apps.flatMap { listRows(for: $0, groupChildren: groupChildren) }
        let listed = apps.filter { !$0.isNegligible }

        return (
            ProcessSample(
                topCPU: topN(items: rows, by: .cpu, limit: limit),
                topMemory: topN(items: rows, by: .memory, limit: limit),
                topDisk: topN(items: rows.filter { $0.diskBytesPerSec > 0 }, by: .disk, limit: limit),
                topEnergy: topN(items: rows.filter { $0.energyWatts > 0 }, by: .energy, limit: limit),
                skippedCount: skippedCount,
                topGPU: topN(items: rows.filter { $0.gpuPercent >= 0.5 }, by: .gpu, limit: limit),
                apps: listed,
                negligibleAppCount: apps.count - listed.count
            ),
            newRecords
        )
    }

    /// Every app with the processes inside it, busiest first.
    ///
    /// Helpers and XPC children count towards their app when they live inside the same bundle, or
    /// share a bundle ID when the path is unknown. Processes outside an app are joined by name.
    public static func appUsage(
        currentSnapshots: [RawProcessSnapshot],
        previousRecords: [Int32: ProcessCPURecord]
    ) -> [AppUsage] {
        enum Key: Hashable {
            case bundle(String)
            case name(String)
        }
        let groups = Dictionary(grouping: currentSnapshots) { snap -> Key in
            if let bundle = snap.appPath ?? snap.bundleID, !bundle.isEmpty { return .bundle(bundle) }
            return .name(snap.name)
        }

        // Sorted by age, so that of two copies of an app the older one keeps the bundle ID as its id.
        let mains = groups.values.compactMap { group in
            group.min(by: isBetterMain).map { (main: $0, group: group) }
        }.sorted { ($0.main.startTime, $0.main.pid) < ($1.main.startTime, $1.main.pid) }

        var usedIDs: Set<String> = []
        var apps: [AppUsage] = []
        for (main, group) in mains {
            let bundleID = main.bundleID ?? group.lazy.compactMap(\.bundleID).first
            let candidates = [bundleID, main.appPath, main.name].compactMap { $0 }.filter { !$0.isEmpty }
            let id = candidates.first { !usedIDs.contains($0) } ?? "\(main.name)#\(main.pid)"
            usedIDs.insert(id)
            apps.append(
                AppUsage(
                    id: id,
                    name: main.name,
                    bundleID: bundleID,
                    appPath: main.appPath,
                    mainPID: main.pid,
                    startDate: main.startDate,
                    owner: main.owner,
                    parts: group.map { part(for: $0, previous: previousRecords[$0.pid]) }
                )
            )
        }

        return apps.sorted { a, b in
            if a.cpuPercent != b.cpuPercent { return a.cpuPercent > b.cpuPercent }
            if a.memoryBytes != b.memoryBytes { return a.memoryBytes > b.memoryBytes }
            return a.id < b.id
        }
    }

    /// The app's own executable wins; among equals, the one that started first.
    private static func isBetterMain(_ a: RawProcessSnapshot, _ b: RawProcessSnapshot) -> Bool {
        if a.isMainProcess != b.isMainProcess { return a.isMainProcess }
        return (a.startTime, a.pid) < (b.startTime, b.pid)
    }

    private static func part(for snap: RawProcessSnapshot, previous: ProcessCPURecord?) -> AppUsage.Part {
        // A different start time means the process ID was reused, so the old counters belong to another process.
        let prev = previous.flatMap { $0.startTime == snap.startTime ? $0 : nil }
        func perSecond(_ counter: KeyPath<ProcessCPURecord, UInt64>, _ current: UInt64) -> Double {
            guard let prev else { return 0 }
            return RateMath.bytesPerSecond(
                previous: prev[keyPath: counter],
                current: current,
                elapsedSeconds: snap.timestamp.timeIntervalSince(prev.timestamp)
            )
        }
        return AppUsage.Part(
            pid: snap.pid,
            name: snap.processName,
            startDate: snap.startDate,
            // Nanoseconds per second over 10 million is a percentage.
            cpuPercent: perSecond(\.totalCpuTimeNs, snap.totalCpuTimeNs) / 10_000_000,
            memoryBytes: snap.physicalFootprintBytes,
            diskReadBytesPerSec: perSecond(\.diskReadBytes, snap.diskReadBytes),
            diskWriteBytesPerSec: perSecond(\.diskWriteBytes, snap.diskWriteBytes),
            energyWatts: perSecond(\.energyNanojoules, snap.energyNanojoules) / 1_000_000_000,
            // A closed graphics client can lower the total, which counts as 0.
            gpuPercent: min(100, perSecond(\.gpuTimeNs, snap.gpuTimeNs) / 10_000_000)
        )
    }

    /// Rows for the top lists: one per app, and one per process outside an app.
    private static func listRows(for app: AppUsage, groupChildren: Bool) -> [ProcessInfoItem] {
        if groupChildren, app.appPath != nil || app.bundleID != nil {
            return [
                ProcessInfoItem(
                    pid: app.parts.map(\.pid).min() ?? app.mainPID,
                    name: app.name,
                    bundleID: app.bundleID,
                    cpuPercent: app.cpuPercent,
                    memoryBytes: app.memoryBytes,
                    diskBytesPerSec: app.diskBytesPerSec,
                    energyWatts: app.energyWatts,
                    gpuPercent: app.gpuPercent,
                    appPath: app.appPath
                )
            ]
        }
        return app.parts.map { part in
            ProcessInfoItem(
                pid: part.pid,
                name: app.name,
                bundleID: app.bundleID,
                cpuPercent: part.cpuPercent,
                memoryBytes: part.memoryBytes,
                diskBytesPerSec: part.diskReadBytesPerSec + part.diskWriteBytesPerSec,
                energyWatts: part.energyWatts,
                gpuPercent: part.gpuPercent,
                appPath: app.appPath
            )
        }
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

