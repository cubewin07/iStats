import Foundation
import Darwin
import iStatsCore

/// Cumulative tick counter snapshot for a single CPU core.
public struct ProcessorTicks: Sendable, Equatable {
    public let user: UInt64
    public let system: UInt64
    public let idle: UInt64
    public let nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

/// Abstract provider for reading CPU processor tick counters, load average, and clock frequency.
public protocol CPUInfoProvider: Sendable {
    /// Returns cumulative tick snapshots across all cores on the system.
    func processorTicks() throws -> [ProcessorTicks]
    /// Returns system load averages for 1, 5, and 15 minute intervals if available.
    func loadAverage() throws -> LoadAverage?
    /// Returns CPU clock frequency in Hertz if exposed by hardware / sysctl.
    func cpuFrequencyHz() throws -> UInt64?
    /// Returns CPU cluster topology (Efficiency vs Performance core counts) if available.
    func cpuTopology() throws -> (efficiencyCount: Int, performanceCount: Int)?
    /// Mean clock of each kind of core while running, or nil where it cannot be read.
    func clusterClocksHz() -> (performance: UInt64?, efficiency: UInt64?)
}

public extension CPUInfoProvider {
    func loadAverage() throws -> LoadAverage? { nil }
    func cpuFrequencyHz() throws -> UInt64? { nil }
    func cpuTopology() throws -> (efficiencyCount: Int, performanceCount: Int)? { nil }
    func clusterClocksHz() -> (performance: UInt64?, efficiency: UInt64?) { (nil, nil) }
}

/// Darwin Mach and sysctl implementation of `CPUInfoProvider`.
public struct HostProcessorInfoProvider: CPUInfoProvider {
    public init() {}

    public func processorTicks() throws -> [ProcessorTicks] {
        var processorCount: natural_t = 0
        var processorInfo: processor_info_array_t? = nil
        var processorInfoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(
            HostPort.shared,
            PROCESSOR_CPU_LOAD_INFO,
            &processorCount,
            &processorInfo,
            &processorInfoCount
        )

        guard result == KERN_SUCCESS else {
            throw SamplerError.systemCallFailed("host_processor_info failed with kern_return_t: \(result)")
        }

        guard let info = processorInfo else {
            throw SamplerError.systemCallFailed("host_processor_info returned null pointer")
        }

        defer {
            let size = vm_size_t(Int(processorInfoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let expectedCount = processorCount * natural_t(CPU_STATE_MAX)
        guard processorInfoCount >= expectedCount else {
            throw SamplerError.systemCallFailed(
                "host_processor_info returned insufficient data: \(processorInfoCount) < \(expectedCount)"
            )
        }

        var ticks = [ProcessorTicks]()
        ticks.reserveCapacity(Int(processorCount))

        for i in 0..<Int(processorCount) {
            let base = i * Int(CPU_STATE_MAX)
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            ticks.append(ProcessorTicks(user: user, system: system, idle: idle, nice: nice))
        }

        return ticks
    }

    public func loadAverage() throws -> LoadAverage? {
        var load = loadavg()
        var size = MemoryLayout<loadavg>.size
        let result = sysctlbyname("vm.loadavg", &load, &size, nil, 0)
        guard result == 0 else {
            throw SamplerError.systemCallFailed("sysctl vm.loadavg failed with errno: \(errno)")
        }
        guard load.fscale > 0 else {
            throw SamplerError.systemCallFailed("sysctl vm.loadavg returned invalid scale: \(load.fscale)")
        }
        let scale = Double(load.fscale)
        return LoadAverage(
            oneMinute: Double(load.ldavg.0) / scale,
            fiveMinute: Double(load.ldavg.1) / scale,
            fifteenMinute: Double(load.ldavg.2) / scale
        )
    }

    public func cpuFrequencyHz() throws -> UInt64? {
        // Intel publishes a fixed clock through sysctl; Apple Silicon needs IOReport.
        var frequency: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        if sysctlbyname("hw.cpufrequency", &frequency, &size, nil, 0) == 0, frequency > 0 {
            return frequency
        }
        size = MemoryLayout<UInt64>.size
        if sysctlbyname("hw.cpufrequency_max", &frequency, &size, nil, 0) == 0, frequency > 0 {
            return frequency
        }
        return CPUFrequencyReader.shared.performanceHz()
    }

    public func clusterClocksHz() -> (performance: UInt64?, efficiency: UInt64?) {
        let now = Date()
        return (CPUFrequencyReader.shared.performanceHz(at: now), CPUFrequencyReader.shared.efficiencyHz(at: now))
    }

    public func cpuTopology() throws -> (efficiencyCount: Int, performanceCount: Int)? {
        var nperflevels: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.nperflevels", &nperflevels, &size, nil, 0) == 0, nperflevels > 1 else {
            return nil
        }

        var pCount: Int = 0
        var eCount: Int = 0

        for i in 0..<nperflevels {
            var nameBuffer = [CChar](repeating: 0, count: 64)
            var nameSize = nameBuffer.count
            let nameKey = "hw.perflevel\(i).name"
            guard sysctlbyname(nameKey, &nameBuffer, &nameSize, nil, 0) == 0 else { continue }
            let name = String(cString: nameBuffer).trimmingCharacters(in: .whitespacesAndNewlines)

            var logicalCpu: Int32 = 0
            var cpuSize = MemoryLayout<Int32>.size
            let cpuKey = "hw.perflevel\(i).logicalcpu"
            guard sysctlbyname(cpuKey, &logicalCpu, &cpuSize, nil, 0) == 0, logicalCpu > 0 else { continue }

            if name.caseInsensitiveCompare("Performance") == .orderedSame {
                pCount = Int(logicalCpu)
            } else if name.caseInsensitiveCompare("Efficiency") == .orderedSame {
                eCount = Int(logicalCpu)
            }
        }

        if pCount > 0 || eCount > 0 {
            return (efficiencyCount: eCount, performanceCount: pCount)
        }
        return nil
    }
}

/// Concrete sampler for CPU utilization (aggregate, per-core, user/system/idle, loadavg, frequency, topology).
///
/// Conforms to `Sampler` (Requirement 1.1, 1.2, 1.3, 1.4, 1.5). Keeps previous tick snapshot and computes
/// rates via pure rate math (`RateMath`).
public final class CPUSampler: Sampler, @unchecked Sendable {
    public let category: MetricCategory = .cpu

    private let provider: any CPUInfoProvider
    private let lock = NSLock()
    private var previousTicks: [ProcessorTicks]?
    private var cachedTopology: (efficiencyCount: Int, performanceCount: Int)??

    public init(provider: any CPUInfoProvider = HostProcessorInfoProvider()) {
        self.provider = provider
    }

    /// Samples CPU metrics. Runs off the main thread.
    public func sample() throws -> CPUSample {
        let currentTicks = try provider.processorTicks()
        let loadAvg = try? provider.loadAverage()
        let frequency = try? provider.cpuFrequencyHz()

        let topology: (efficiencyCount: Int, performanceCount: Int)?
        lock.lock()
        if let cached = cachedTopology {
            topology = cached
        } else {
            let fetched = try? provider.cpuTopology()
            cachedTopology = fetched
            topology = fetched
        }
        let previous = previousTicks
        previousTicks = currentTicks
        lock.unlock()

        // Without two kinds of core there are no clusters to tell apart, and nothing to ask IOReport.
        let clocks = topology == nil ? (performance: nil, efficiency: nil) : provider.clusterClocksHz()
        if topology == nil {
            MissingReadingLog.shared.report("cluster clocks", missing: "this Mac has one kind of core")
        }

        return Self.calculateSample(
            previous: previous,
            current: currentTicks,
            loadAverage: loadAvg,
            frequencyHz: frequency,
            efficiencyCoreCount: topology?.efficiencyCount,
            performanceCoreCount: topology?.performanceCount,
            performanceClockHz: clocks.performance,
            efficiencyClockHz: clocks.efficiency
        )
    }

    /// Pure calculation function deriving utilization percentages and metrics from tick snapshots.
    public static func calculateSample(
        previous: [ProcessorTicks]?,
        current: [ProcessorTicks],
        loadAverage: LoadAverage? = nil,
        frequencyHz: UInt64? = nil,
        efficiencyCoreCount: Int? = nil,
        performanceCoreCount: Int? = nil,
        performanceClockHz: UInt64? = nil,
        efficiencyClockHz: UInt64? = nil
    ) -> CPUSample {
        let efficiencyClockHz = (efficiencyCoreCount ?? 0) > 0 ? efficiencyClockHz : nil
        guard let previous, previous.count == current.count, !current.isEmpty else {
            // First sample or mismatched topology: return 0% utilization without negative spikes
            return CPUSample(
                totalUsage: 0.0,
                perCore: Array(repeating: 0.0, count: current.count),
                user: 0.0,
                system: 0.0,
                idle: 0.0,
                loadAverage: loadAverage,
                frequencyHz: frequencyHz,
                efficiencyCoreCount: efficiencyCoreCount,
                performanceCoreCount: performanceCoreCount,
                performanceClockHz: performanceClockHz,
                efficiencyClockHz: efficiencyClockHz
            )
        }

        var totalUserDelta: UInt64 = 0
        var totalSystemDelta: UInt64 = 0
        var totalIdleDelta: UInt64 = 0
        var totalNiceDelta: UInt64 = 0
        var perCoreUsages = [Double]()
        perCoreUsages.reserveCapacity(current.count)

        for i in 0..<current.count {
            let prev = previous[i]
            let curr = current[i]

            let uDelta = RateMath.counterDelta(previous: prev.user, current: curr.user)
            let sDelta = RateMath.counterDelta(previous: prev.system, current: curr.system)
            let iDelta = RateMath.counterDelta(previous: prev.idle, current: curr.idle)
            let nDelta = RateMath.counterDelta(previous: prev.nice, current: curr.nice)

            totalUserDelta += uDelta
            totalSystemDelta += sDelta
            totalIdleDelta += iDelta
            totalNiceDelta += nDelta

            let coreBusy = uDelta + sDelta + nDelta
            let coreTotal = coreBusy + iDelta
            let coreUsage = RateMath.cpuUsagePercent(busyDelta: Double(coreBusy), totalDelta: Double(coreTotal))
            perCoreUsages.append(coreUsage)
        }

        let totalBusyDelta = totalUserDelta + totalSystemDelta + totalNiceDelta
        let totalDelta = totalBusyDelta + totalIdleDelta

        let totalUsage = RateMath.cpuUsagePercent(busyDelta: Double(totalBusyDelta), totalDelta: Double(totalDelta))
        let userPercent = RateMath.cpuUsagePercent(
            busyDelta: Double(totalUserDelta + totalNiceDelta),
            totalDelta: Double(totalDelta)
        )
        let systemPercent = RateMath.cpuUsagePercent(
            busyDelta: Double(totalSystemDelta),
            totalDelta: Double(totalDelta)
        )
        let idlePercent = RateMath.cpuUsagePercent(
            busyDelta: Double(totalIdleDelta),
            totalDelta: Double(totalDelta)
        )

        return CPUSample(
            totalUsage: totalUsage,
            perCore: perCoreUsages,
            user: userPercent,
            system: systemPercent,
            idle: idlePercent,
            loadAverage: loadAverage,
            frequencyHz: frequencyHz,
            efficiencyCoreCount: efficiencyCoreCount,
            performanceCoreCount: performanceCoreCount,
            performanceClockHz: performanceClockHz,
            efficiencyClockHz: efficiencyClockHz
        )
    }
}
