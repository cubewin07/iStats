import Foundation
import Darwin
import IOKit
import iStatsCore

/// Raw disk I/O counter snapshot across block storage devices.
public struct RawDiskIOCounters: Sendable, Equatable {
    public let bytesRead: UInt64
    public let bytesWritten: UInt64
    public let readOps: UInt64
    public let writeOps: UInt64

    public init(bytesRead: UInt64, bytesWritten: UInt64, readOps: UInt64, writeOps: UInt64) {
        self.bytesRead = bytesRead
        self.bytesWritten = bytesWritten
        self.readOps = readOps
        self.writeOps = writeOps
    }
}

/// Abstract provider for reading disk capacity and block storage statistics.
public protocol DiskInfoProvider: Sendable {
    /// Returns capacity information for all currently mounted volumes.
    func mountedVolumes() throws -> [VolumeCapacity]

    /// Returns aggregate raw disk I/O counters, or nil if unavailable.
    func diskIOCounters() throws -> RawDiskIOCounters?
    /// SSD wear, or nil where the drive does not report it.
    func health() -> DiskHealth?
    /// Mount points worth asking for purgeable space: on this Mac's own drives, and shown to people.
    func mountPointsWithPurgeableSpace() -> Set<String>
    /// Bytes macOS can free by itself, or nil if the volume does not say. Slow: about 20 ms of processor time.
    func purgeableBytes(mountPoint: String) -> UInt64?
}

public extension DiskInfoProvider {
    func health() -> DiskHealth? { nil }
    func mountPointsWithPurgeableSpace() -> Set<String> { [] }
    func purgeableBytes(mountPoint: String) -> UInt64? { nil }
}

/// Purgeable space per volume, read at most once a minute and only while a panel shows it (ADR 0019).
///
/// Looking it up is slow and can take long, so it happens on a queue of its own and never delays a disk reading.
final class PurgeableSpaceCache: @unchecked Sendable {
    private struct Entry {
        let bytes: UInt64?
        let readAt: Date
    }

    private let provider: any DiskInfoProvider
    private let lifetime: TimeInterval
    private let log: MissingReadingLog
    private let queue = DispatchQueue(label: "com.istats.purgeable", qos: .utility)
    private let lock = NSLock()
    private var isWanted = false
    private var isReading = false
    private var entries: [String: Entry] = [:]

    init(provider: any DiskInfoProvider, lifetime: TimeInterval = 60, log: MissingReadingLog = .shared) {
        self.provider = provider
        self.lifetime = lifetime
        self.log = log
    }

    func setWanted(_ wanted: Bool) {
        lock.withLock { isWanted = wanted }
    }

    /// The last known bytes per mount point. Empty while no panel asks. Values too old to trust are left out.
    func bytes(at now: Date = Date()) -> [String: UInt64] {
        lock.withLock {
            guard isWanted else { return [:] }
            return entries.filter { abs(now.timeIntervalSince($0.value.readAt)) < 2 * lifetime }.compactMapValues(\.bytes)
        }
    }

    /// Looks up what is due. Returns at once; `completion` runs on the cache's queue if anything was read.
    func refresh(at now: Date = Date(), completion: (@Sendable () -> Void)? = nil) {
        // One at a time: a volume that never answers must not pile up more requests.
        let starts = lock.withLock {
            guard isWanted, !isReading else { return false }
            isReading = true
            return true
        }
        guard starts else { return }
        queue.async { [self] in
            let didRead = readDue(at: now)
            lock.withLock { isReading = false }
            if didRead { completion?() }
        }
    }

    private func readDue(at now: Date) -> Bool {
        let mountPoints = provider.mountPointsWithPurgeableSpace()
        let due = lock.withLock {
            // Ejected volumes are forgotten here.
            entries = entries.filter { mountPoints.contains($0.key) }
            return mountPoints.filter { point in
                entries[point].map { abs(now.timeIntervalSince($0.readAt)) >= lifetime } ?? true
            }
        }
        var silent: Set<String> = []
        for mountPoint in due.sorted() {
            let bytes = provider.purgeableBytes(mountPoint: mountPoint)
            lock.withLock { entries[mountPoint] = Entry(bytes: bytes, readAt: now) }
            if bytes == nil { silent.insert(mountPoint) }
        }
        // Volume names stay out of the log.
        if due.contains("/") {
            log.report("purgeable space of the startup volume", missing: silent.contains("/") ? "macOS does not report it" : nil)
        }
        if due.contains(where: { $0 != "/" }) {
            log.report("purgeable space of another volume", missing: silent.subtracting(["/"]).isEmpty ? nil : "macOS does not report it")
        }
        return !due.isEmpty
    }
}

/// Remembers volume names for a minute. Looking one up is slow and allocates, and names rarely change.
final class VolumeNameCache: @unchecked Sendable {
    static let shared = VolumeNameCache()

    private let lifetime: TimeInterval
    private let lock = NSLock()
    private var names: [String: (name: String, readAt: Date)] = [:]

    init(lifetime: TimeInterval = 60) {
        self.lifetime = lifetime
    }

    func name(for mountPoint: String, now: Date = Date(), lookUp: () -> String) -> String {
        lock.lock()
        defer { lock.unlock() }
        // Expired entries go too, so ejected volumes are not kept.
        names = names.filter { abs(now.timeIntervalSince($0.value.readAt)) < lifetime }
        if let known = names[mountPoint] { return known.name }
        let name = lookUp()
        names[mountPoint] = (name, now)
        return name
    }
}

/// Darwin `getfsstat` and IOKit `IOBlockStorageDriver` implementation of `DiskInfoProvider`.
public struct HostDiskInfoProvider: DiskInfoProvider {
    public init() {}

    public func health() -> DiskHealth? { SSDHealthReader.read() }

    /// Without network drives, which can hang, and without the system's hidden volumes,
    /// which share the startup drive's space.
    public func mountPointsWithPurgeableSpace() -> Set<String> {
        let shown = (try? Self.fileSystems())?.filter {
            $0.f_flags & UInt32(MNT_LOCAL) != 0 && $0.f_flags & UInt32(MNT_DONTBROWSE) == 0
        }
        return Set((shown ?? []).map(Self.mountPoint))
    }

    public func purgeableBytes(mountPoint: String) -> UInt64? {
        autoreleasepool {
            let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
            guard let values = try? URL(fileURLWithPath: mountPoint).resourceValues(forKeys: keys),
                  let available = values.volumeAvailableCapacity,
                  let important = values.volumeAvailableCapacityForImportantUsage else { return nil }
            return Self.purgeableBytes(important: important, available: Int64(available))
        }
    }

    /// Formats other than APFS answer 0 for important use although they have free space: that means unknown.
    static func purgeableBytes(important: Int64, available: Int64) -> UInt64? {
        guard available >= 0, important > 0 || available == 0 else { return nil }
        return UInt64(max(0, important - available))
    }

    private static func mountPoint(of fileSystem: Darwin.statfs) -> String {
        var fileSystem = fileSystem
        return withUnsafePointer(to: &fileSystem.f_mntonname) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }

    /// Every mounted file system, from what the kernel remembers. Never waits for a drive.
    private static func fileSystems() throws -> [Darwin.statfs] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else {
            throw SamplerError.systemCallFailed("getfsstat count query returned \(count), errno: \(errno)")
        }

        let buffer = Array<Darwin.statfs>(unsafeUninitializedCapacity: Int(count)) { buf, initializedCount in
            let result = getfsstat(buf.baseAddress, Int32(MemoryLayout<Darwin.statfs>.size * Int(count)), MNT_NOWAIT)
            initializedCount = result >= 0 ? Int(result) : 0
        }

        guard !buffer.isEmpty else {
            throw SamplerError.systemCallFailed("getfsstat data retrieval failed with errno: \(errno)")
        }

        return buffer
    }

    public func mountedVolumes() throws -> [VolumeCapacity] {
        var volumes: [VolumeCapacity] = []

        for fs in try Self.fileSystems() {
            let mountPoint = Self.mountPoint(of: fs)
            guard !mountPoint.isEmpty else { continue }

            let blockSize = UInt64(fs.f_bsize)
            let totalBlocks = UInt64(fs.f_blocks)
            let freeBlocks = UInt64(fs.f_bavail)

            let totalBytes = totalBlocks * blockSize
            let freeBytes = freeBlocks * blockSize
            let usedBytes = totalBytes >= freeBytes ? (totalBytes - freeBytes) : UInt64(0)

            // Ignore 0-byte pseudo/virtual mounts
            guard totalBytes > 0 else { continue }

            let name = VolumeNameCache.shared.name(for: mountPoint) { Self.lookUpName(mountPoint: mountPoint) }

            volumes.append(
                VolumeCapacity(
                    name: name,
                    mountPoint: mountPoint,
                    total: totalBytes,
                    used: usedBytes,
                    free: freeBytes,
                    isHidden: fs.f_flags & UInt32(MNT_DONTBROWSE) != 0
                )
            )
        }

        // Sort deterministically: root first, then by mount point
        return volumes.sorted { v1, v2 in
            if v1.mountPoint == "/" { return true }
            if v2.mountPoint == "/" { return false }
            return v1.mountPoint < v2.mountPoint
        }
    }

    private static func lookUpName(mountPoint: String) -> String {
        let url = URL(fileURLWithPath: mountPoint)
        let values = try? url.resourceValues(forKeys: [.volumeNameKey, .volumeLocalizedNameKey])
        let name = values?.volumeLocalizedName ?? values?.volumeName ?? FileManager.default.displayName(atPath: mountPoint)
        if !name.isEmpty { return name }
        if mountPoint == "/" { return "Macintosh HD" }
        return url.lastPathComponent.isEmpty ? mountPoint : url.lastPathComponent
    }

    /// Queries IOKit registry for all `IOBlockStorageDriver` services and sums their statistics.
    public func diskIOCounters() throws -> RawDiskIOCounters? {
        var iterator: io_iterator_t = 0
        let matchingDict = IOServiceMatching("IOBlockStorageDriver")
        guard let matchingDict = matchingDict else {
            return nil
        }

        let result = IOServiceGetMatchingServices(kIOMainPortDefault, matchingDict, &iterator)
        guard result == KERN_SUCCESS, iterator != 0 else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var totalReadBytes: UInt64 = 0
        var totalWriteBytes: UInt64 = 0
        var totalReadOps: UInt64 = 0
        var totalWriteOps: UInt64 = 0
        var foundAnyStats = false

        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }

            guard let props = IORegistryEntryCreateCFProperty(
                entry,
                "Statistics" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            let readBytes = (props["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            let writeBytes = (props["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            let readOps = (props["Operations (Read)"] as? NSNumber)?.uint64Value ?? 0
            let writeOps = (props["Operations (Write)"] as? NSNumber)?.uint64Value ?? 0

            totalReadBytes += readBytes
            totalWriteBytes += writeBytes
            totalReadOps += readOps
            totalWriteOps += writeOps
            foundAnyStats = true
        }

        guard foundAnyStats else { return nil }

        return RawDiskIOCounters(
            bytesRead: totalReadBytes,
            bytesWritten: totalWriteBytes,
            readOps: totalReadOps,
            writeOps: totalWriteOps
        )
    }
}

/// Historical disk I/O state for rate calculation.
public struct DiskIOState: Sendable, Equatable {
    public let bytesRead: UInt64
    public let bytesWritten: UInt64
    public let readOps: UInt64
    public let writeOps: UInt64
    public let timestamp: Date

    public init(bytesRead: UInt64, bytesWritten: UInt64, readOps: UInt64, writeOps: UInt64, timestamp: Date) {
        self.bytesRead = bytesRead
        self.bytesWritten = bytesWritten
        self.readOps = readOps
        self.writeOps = writeOps
        self.timestamp = timestamp
    }
}

/// Concrete sampler for mounted disk volume capacity and I/O metrics.
///
/// Conforms to `Sampler` (Requirements 7.1, 7.2, 7.3). All Darwin filesystem and IOKit calls
/// run off the main thread under `SampleScheduler`. When I/O statistics are unavailable,
/// degrades gracefully with `io: nil` without blocking capacity reporting.
public final class DiskSampler: Sampler, @unchecked Sendable {
    public let category: MetricCategory = .disk

    private let provider: any DiskInfoProvider
    private let purgeable: PurgeableSpaceCache
    private let lock = NSLock()
    private var previousIOState: DiskIOState?
    private var cachedHealth: (value: DiskHealth?, readAt: Date)?
    /// Wear changes over weeks, so the SMART log is read rarely.
    private static let healthInterval: TimeInterval = 600

    public init(provider: any DiskInfoProvider = HostDiskInfoProvider()) {
        self.provider = provider
        self.purgeable = PurgeableSpaceCache(provider: provider)
    }

    /// Turns purgeable space on or off for the readings that follow.
    func setReadsPurgeableSpace(_ wanted: Bool) {
        purgeable.setWanted(wanted)
    }

    /// Looks it up now if it is due. `completion` runs on a background queue if there is something new to show.
    func refreshPurgeableSpace(completion: @escaping @Sendable () -> Void) {
        purgeable.refresh(completion: completion)
    }

    /// Samples disk metrics for all currently mounted volumes and I/O rates. Runs off the main thread.
    public func sample() throws -> DiskSample {
        purgeable.refresh()
        let purgeableBytes = purgeable.bytes()
        let volumes = try provider.mountedVolumes().map { volume in
            purgeableBytes[volume.mountPoint].map { volume.with(purgeable: $0) } ?? volume
        }
        let currentTimestamp = Date()

        let rawIO: RawDiskIOCounters?
        do {
            rawIO = try provider.diskIOCounters()
        } catch {
            rawIO = nil
        }

        lock.lock()
        let prev = previousIOState
        let (diskIO, newPrev) = Self.calculateIOSample(
            previous: prev,
            current: rawIO,
            currentTimestamp: currentTimestamp
        )
        self.previousIOState = newPrev
        if cachedHealth.map({ currentTimestamp.timeIntervalSince($0.readAt) >= Self.healthInterval }) ?? true {
            cachedHealth = (provider.health(), currentTimestamp)
        }
        let health = cachedHealth?.value
        lock.unlock()

        return DiskSample(volumes: volumes, io: diskIO, health: health)
    }

    /// Pure calculation function deriving throughput rates from I/O counter snapshots.
    public static func calculateIOSample(
        previous: DiskIOState?,
        current: RawDiskIOCounters?,
        currentTimestamp: Date
    ) -> (io: DiskIO?, newPrevious: DiskIOState?) {
        guard let current = current else {
            return (io: nil, newPrevious: previous)
        }

        let io: DiskIO
        if let previous = previous, currentTimestamp > previous.timestamp {
            let elapsed = currentTimestamp.timeIntervalSince(previous.timestamp)
            let readBytesRate = RateMath.bytesPerSecond(
                previous: previous.bytesRead,
                current: current.bytesRead,
                elapsedSeconds: elapsed
            )
            let writeBytesRate = RateMath.bytesPerSecond(
                previous: previous.bytesWritten,
                current: current.bytesWritten,
                elapsedSeconds: elapsed
            )
            let deltaReadOps = Double(RateMath.counterDelta(previous: previous.readOps, current: current.readOps))
            let deltaWriteOps = Double(RateMath.counterDelta(previous: previous.writeOps, current: current.writeOps))
            let readOpsRate = elapsed > 0 ? (deltaReadOps / elapsed) : 0.0
            let writeOpsRate = elapsed > 0 ? (deltaWriteOps / elapsed) : 0.0

            io = DiskIO(
                bytesReadPerSec: readBytesRate,
                bytesWrittenPerSec: writeBytesRate,
                readOpsPerSec: readOpsRate,
                writeOpsPerSec: writeOpsRate
            )
        } else {
            // First sample or non-forward clock: 0 rates
            io = DiskIO(
                bytesReadPerSec: 0.0,
                bytesWrittenPerSec: 0.0,
                readOpsPerSec: 0.0,
                writeOpsPerSec: 0.0
            )
        }

        let newPrevious = DiskIOState(
            bytesRead: current.bytesRead,
            bytesWritten: current.bytesWritten,
            readOps: current.readOps,
            writeOps: current.writeOps,
            timestamp: currentTimestamp
        )

        return (io: io, newPrevious: newPrevious)
    }
}
