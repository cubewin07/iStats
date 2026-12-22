import Foundation

/// One app's use of one resource at a moment.
public struct AppUse: Sendable, Equatable, Identifiable {
    public let pid: Int32
    public let name: String
    public let bundleID: String?
    public let appPath: String?
    /// CPU and GPU: percent of the whole Mac. Memory: bytes. Disk: bytes per second. Energy: watts.
    public let value: Double

    public var id: String { appPath ?? "\(name)#\(pid)" }

    public init(pid: Int32, name: String, bundleID: String? = nil, appPath: String? = nil, value: Double) {
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
        self.appPath = appPath
        self.value = value
    }
}

/// The busiest apps at one moment, per resource.
public struct AppMoment: Sendable, Equatable {
    public let timestamp: Date
    public let cpu: [AppUse]
    public let memory: [AppUse]
    public let gpu: [AppUse]
    public let disk: [AppUse]
    public let energy: [AppUse]

    /// - Parameter coreCount: converts per-core CPU percent (up to 100 per core) to a share of the whole Mac.
    public init(sample: ProcessSample, coreCount: Int, timestamp: Date, limit: Int = 4) {
        func uses(_ items: [ProcessInfoItem], _ value: (ProcessInfoItem) -> Double, floor: Double) -> [AppUse] {
            items
                .map { AppUse(pid: $0.pid, name: $0.name, bundleID: $0.bundleID, appPath: $0.appPath, value: value($0)) }
                .filter { $0.value >= floor }
                .prefix(limit)
                .map { $0 }
        }
        let cores = Double(max(1, coreCount))
        self.timestamp = timestamp
        cpu = uses(sample.topCPU, { min(100, $0.cpuPercent / cores) }, floor: 0.1)
        memory = uses(sample.topMemory, { Double($0.memoryBytes) }, floor: 1)
        gpu = uses(sample.topGPU, \.gpuPercent, floor: 0.5)
        disk = uses(sample.topDisk, \.diskBytesPerSec, floor: 1_000)
        energy = uses(sample.topEnergy, \.energyWatts, floor: 0.05)
    }

    /// Apps that matter for a lane. Heat lists CPU because heat follows load. Network has no per-app source.
    public func apps(for category: MetricCategory?) -> [AppUse] {
        switch category {
        case nil, .cpu?, .thermal?, .fan?: return cpu
        case .memory?: return memory
        case .gpu?: return gpu
        case .disk?: return disk
        case .power?: return energy
        case .network?: return []
        }
    }
}

/// Which apps were busy over the last 24 hours, in memory only (ADR 0006, ADR 0014).
public struct AppHistory: Sendable, Equatable {
    public static let sampleInterval: TimeInterval = 30
    public static let capacity = Int(24 * 3600 / sampleInterval)

    private var moments = RingBuffer<AppMoment>(capacity: AppHistory.capacity)

    public init() {}

    public var count: Int { moments.count }

    /// Adds a moment. Out-of-order moments are ignored so lookups can rely on time order.
    public mutating func add(_ moment: AppMoment) {
        if let last = moments.latest, moment.timestamp <= last.timestamp { return }
        moments.append(moment)
    }

    /// The recorded moment in `range` where `category` was used the most, or the closest one just after it.
    ///
    /// A moment describes the 30 seconds before its timestamp, so the lookup reaches that far past the end.
    public func busiest(in range: Range<Date>, for category: MetricCategory?) -> AppMoment? {
        let end = range.upperBound.addingTimeInterval(Self.sampleInterval)
        var best: AppMoment?
        var bestTotal = -1.0
        for moment in moments.elements where moment.timestamp >= range.lowerBound && moment.timestamp < end {
            let total = moment.apps(for: category).reduce(0) { $0 + $1.value }
            if total > bestTotal {
                best = moment
                bestTotal = total
            }
        }
        return best
    }

    public mutating func clear() {
        self = AppHistory()
    }
}
