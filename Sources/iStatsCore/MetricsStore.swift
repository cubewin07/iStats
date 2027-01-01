import Foundation

/// A lightweight timestamped scalar data point for extended history trend charts (Task 7.6).
public struct ScalarPoint: Sendable, Equatable, Codable {
    public let timestamp: Date
    public let value: Double

    public init(timestamp: Date = Date(), value: Double) {
        self.timestamp = timestamp
        self.value = value
    }
}

/// Identifiers for chartable scalar series retained across extended time horizons (1m / 5m / 15m).
public enum ScalarSeriesKey: String, CaseIterable, Identifiable, Sendable, Codable {
    case cpuUser
    case cpuSystem
    case memoryUsedPercent
    case gpuUtilization
    case thermalPeakCelsius
    case fanMaxRPM
    case networkInBytesPerSec
    case networkOutBytesPerSec
    case diskReadBytesPerSec
    case diskWriteBytesPerSec
    case powerWatts
    case powerChargePercent
    // The hottest sensor of each part.
    case thermalCPU
    case thermalGPU
    case thermalMemory
    case thermalStorage
    case thermalBattery
    /// `MemoryPressure.severityRank`: 0 normal, 1 warning, 2 critical.
    case memoryPressure
    case networkLatencyMs
    case gpuRenderer
    case gpuTiler

    public var id: String { rawValue }
}

/// An in-memory, fixed-capacity ring buffer store per metric category holding the
/// last N samples for live graph rendering and telemetry inspection (Requirement 10.2).
///
/// Telemetry is held strictly in memory and is never persisted to disk or sent over
/// the network (ADR 0006).
public struct MetricsStore: Sendable, Equatable {
    /// Default number of samples retained per category (e.g., 60 samples).
    public static let defaultCapacity: Int = 60

    /// Extended number of samples retained for lightweight scalar series buffers (900 samples = 15m @ 1s).
    public static let defaultScalarCapacity: Int = 900

    /// Default number of connection status grid cells retained in memory (60 = 3×20 grid).
    public static let defaultConnectionStatusCapacity: Int = 60

    private static let thermalParts: [(source: MetricSource, key: ScalarSeriesKey)] = [
        (.cpu, .thermalCPU), (.gpu, .thermalGPU), (.memory, .thermalMemory),
        (.ssd, .thermalStorage), (.battery, .thermalBattery)
    ]

    private var buffers: [MetricCategory: RingBuffer<MetricReading>]
    private var scalarBuffers: [ScalarSeriesKey: RingBuffer<ScalarPoint>]
    /// Download and upload rates per network interface, as long as the scalar series.
    private var interfaceBuffers: [String: RingBuffer<DualChartPoint>] = [:]
    private var connectionStatusBuffer: RingBuffer<ConnectionStatusPoint>
    private var minuteSeries: [ScalarSeriesKey: MinuteSeries] = [:]
    /// Watts of the graphics chip for the hour of the Power panel, which is all that shows them. About 2 KB instead of a series.
    public private(set) var gpuWattMinutes = MinuteSeries(minutes: 62)
    public let defaultBufferCapacity: Int
    public let categoryCapacities: [MetricCategory: Int]
    public let scalarCapacity: Int

    /// Initializes a `MetricsStore` with a default capacity and optional per-category overrides.
    /// - Parameters:
    ///   - defaultCapacity: The capacity used for categories not explicitly overridden. Must be > 0.
    ///   - categoryCapacities: Optional per-category capacity overrides. All values must be > 0.
    ///   - scalarCapacity: The capacity for extended scalar buffers (default 900). Must be > 0.
    public init(
        defaultCapacity: Int = MetricsStore.defaultCapacity,
        categoryCapacities: [MetricCategory: Int] = [:],
        scalarCapacity: Int = MetricsStore.defaultScalarCapacity
    ) {
        precondition(defaultCapacity > 0, "defaultCapacity must be > 0")
        precondition(scalarCapacity > 0, "scalarCapacity must be > 0")
        for (category, cap) in categoryCapacities {
            precondition(cap > 0, "Capacity for \(category) must be > 0")
        }

        self.defaultBufferCapacity = defaultCapacity
        self.categoryCapacities = categoryCapacities
        self.scalarCapacity = scalarCapacity

        var initialBuffers: [MetricCategory: RingBuffer<MetricReading>] = [:]
        for category in MetricCategory.allCases {
            let cap = categoryCapacities[category] ?? defaultCapacity
            initialBuffers[category] = RingBuffer<MetricReading>(capacity: cap)
        }
        self.buffers = initialBuffers

        var initialScalars: [ScalarSeriesKey: RingBuffer<ScalarPoint>] = [:]
        for key in ScalarSeriesKey.allCases {
            initialScalars[key] = RingBuffer<ScalarPoint>(capacity: scalarCapacity)
        }
        self.scalarBuffers = initialScalars
        self.connectionStatusBuffer = RingBuffer<ConnectionStatusPoint>(
            capacity: max(defaultCapacity, MetricsStore.defaultConnectionStatusCapacity)
        )
    }

    // MARK: - Appending Samples

    /// Appends a new reading into the corresponding category's ring buffer.
    /// If at capacity, evicts the oldest reading.
    public mutating func append(_ reading: MetricReading) {
        let category = reading.category
        if buffers[category] == nil {
            let cap = categoryCapacities[category] ?? defaultBufferCapacity
            buffers[category] = RingBuffer<MetricReading>(capacity: cap)
        }
        buffers[category]?.append(reading)
        recordScalarPoints(for: reading)
    }

    private mutating func recordScalarPoints(for reading: MetricReading) {
        switch reading {
        case .cpu(let s):
            record(.cpuUser, at: s.timestamp, s.value.user)
            record(.cpuSystem, at: s.timestamp, s.value.system)
        case .memory(let s):
            if s.value.total > 0 {
                let ratio = (Double(s.value.used) / Double(s.value.total)) * 100.0
                record(.memoryUsedPercent, at: s.timestamp, ratio)
                record(.memoryPressure, at: s.timestamp, Double(s.value.pressure.severityRank))
            }
        case .gpu(let s):
            if let u = s.value.utilization {
                record(.gpuUtilization, at: s.timestamp, u)
            }
            if let renderer = s.value.rendererUtilization {
                record(.gpuRenderer, at: s.timestamp, renderer)
            }
            if let tiler = s.value.tilerUtilization {
                record(.gpuTiler, at: s.timestamp, tiler)
            }
            if let watts = s.value.powerWatts {
                gpuWattMinutes.add(timestamp: s.timestamp.timeIntervalSince1970, value: watts)
            }
        case .thermal(let s):
            if let peak = s.value.peakTemperatureCelsius {
                record(.thermalPeakCelsius, at: s.timestamp, peak)
            }
            for part in Self.thermalParts {
                if let celsius = ThermalSensorClassifier.peakCelsius(in: s.value, for: part.source) {
                    record(part.key, at: s.timestamp, celsius)
                }
            }
        case .fan(let s):
            let maxRPM = Double(s.value.fans.map(\.rpm).max() ?? 0)
            record(.fanMaxRPM, at: s.timestamp, maxRPM)
        case .network(let s):
            record(.networkInBytesPerSec, at: s.timestamp, s.value.totalBytesInPerSec)
            record(.networkOutBytesPerSec, at: s.timestamp, s.value.totalBytesOutPerSec)
            for interface in s.value.interfaces {
                interfaceBuffers[interface.interfaceName, default: RingBuffer(capacity: scalarCapacity)].append(
                    DualChartPoint(timestamp: s.timestamp.timeIntervalSince1970, primary: interface.bytesInPerSec, secondary: interface.bytesOutPerSec)
                )
            }
            if let health = s.value.connectionHealth, !health.isProbing {
                if let latency = health.latencyMs {
                    record(.networkLatencyMs, at: s.timestamp, latency)
                }
                connectionStatusBuffer.append(
                    ConnectionStatusPoint(
                        timestamp: s.timestamp,
                        status: health.status,
                        latencyMs: health.latencyMs,
                        packetLossPercent: health.packetLossPercent,
                        reason: health.reason
                    )
                )
            }
        case .disk(let s):
            if let io = s.value.io {
                record(.diskReadBytesPerSec, at: s.timestamp, io.bytesReadPerSec)
                record(.diskWriteBytesPerSec, at: s.timestamp, io.bytesWrittenPerSec)
            }
        case .power(let s):
            if let draw = s.value.powerDrawWatts {
                record(.powerWatts, at: s.timestamp, draw)
            }
            if let charge = s.value.charge {
                record(.powerChargePercent, at: s.timestamp, charge)
            }
        case .unavailable:
            break
        }
    }

    private mutating func record(_ key: ScalarSeriesKey, at timestamp: Date, _ value: Double) {
        scalarBuffers[key]?.append(ScalarPoint(timestamp: timestamp, value: value))
        minuteSeries[key, default: MinuteSeries()].add(timestamp: timestamp.timeIntervalSince1970, value: value)
    }

    private mutating func clearSeries(_ key: ScalarSeriesKey) {
        scalarBuffers[key]?.clear()
        minuteSeries[key] = nil
    }

    /// Appends multiple readings in chronological order.
    public mutating func append(_ readings: [MetricReading]) {
        for reading in readings {
            append(reading)
        }
    }

    /// Convenience method to wrap and append a raw value.
    public mutating func record(
        category: MetricCategory,
        value: Sendable,
        timestamp: Date = Date(),
        availability: Availability = .available
    ) {
        let reading = MetricReading.wrap(
            category: category,
            value: value,
            timestamp: timestamp,
            availability: availability
        )
        append(reading)
    }

    /// Convenience method to record an unavailable reading.
    public mutating func recordUnavailable(
        category: MetricCategory,
        reason: String,
        timestamp: Date = Date()
    ) {
        let reading = MetricReading.unavailable(
            category: category,
            reason: reason,
            timestamp: timestamp
        )
        append(reading)
    }

    // MARK: - Querying Readings

    /// Returns all readings for a category in chronological order (oldest first, newest last).
    public func readings(for category: MetricCategory) -> [MetricReading] {
        buffers[category]?.elements ?? []
    }

    /// Returns the most recent reading for a category, if any.
    public func latest(for category: MetricCategory) -> MetricReading? {
        buffers[category]?.latest
    }

    /// Returns the number of readings stored for a category.
    public func count(for category: MetricCategory) -> Int {
        buffers[category]?.count ?? 0
    }

    /// Returns the capacity of the ring buffer for a category.
    public func capacity(for category: MetricCategory) -> Int {
        buffers[category]?.capacity ?? (categoryCapacities[category] ?? defaultBufferCapacity)
    }

    /// Returns whether the buffer for a category is empty.
    public func isEmpty(for category: MetricCategory) -> Bool {
        buffers[category]?.isEmpty ?? true
    }

    /// Returns whether the buffer for a category is full (at capacity).
    public func isFull(for category: MetricCategory) -> Bool {
        buffers[category]?.isFull ?? false
    }

    /// Subscript to access readings for a category.
    public subscript(category: MetricCategory) -> [MetricReading] {
        readings(for: category)
    }

    /// Total number of stored readings across all categories.
    public var totalCount: Int {
        buffers.values.reduce(0) { $0 + $1.count }
    }

    /// All categories that currently contain at least one reading.
    public var activeCategories: [MetricCategory] {
        MetricCategory.allCases.filter { count(for: $0) > 0 }
    }

    /// Returns the availability status of the most recent reading for a category, if any.
    public func latestAvailability(for category: MetricCategory) -> Availability? {
        latest(for: category)?.availability
    }

    // MARK: - Typed Extractors

    /// The latest available CPU sample, if present.
    public func latestCPU() -> Sample<CPUSample>? {
        guard case .cpu(let s) = latest(for: .cpu) else { return nil }
        return s
    }

    /// The latest available Memory sample, if present.
    public func latestMemory() -> Sample<MemorySample>? {
        guard case .memory(let s) = latest(for: .memory) else { return nil }
        return s
    }

    /// The latest available Thermal sample, if present.
    public func latestThermal() -> Sample<ThermalSample>? {
        guard case .thermal(let s) = latest(for: .thermal) else { return nil }
        return s
    }

    /// The latest available Fan sample, if present.
    public func latestFan() -> Sample<FanSample>? {
        guard case .fan(let s) = latest(for: .fan) else { return nil }
        return s
    }

    /// The latest available GPU sample, if present.
    public func latestGPU() -> Sample<GPUSample>? {
        guard case .gpu(let s) = latest(for: .gpu) else { return nil }
        return s
    }

    /// The latest available Network sample, if present.
    public func latestNetwork() -> Sample<NetworkSample>? {
        guard case .network(let s) = latest(for: .network) else { return nil }
        return s
    }

    /// The latest available Disk sample, if present.
    public func latestDisk() -> Sample<DiskSample>? {
        guard case .disk(let s) = latest(for: .disk) else { return nil }
        return s
    }

    /// The latest available Power sample, if present.
    public func latestPower() -> Sample<PowerSample>? {
        guard case .power(let s) = latest(for: .power) else { return nil }
        return s
    }

    /// All valid CPU samples currently in history, in chronological order.
    public func cpuHistory() -> [Sample<CPUSample>] {
        readings(for: .cpu).compactMap {
            if case .cpu(let s) = $0 { return s }
            return nil
        }
    }

    /// All valid Memory samples currently in history, in chronological order.
    public func memoryHistory() -> [Sample<MemorySample>] {
        readings(for: .memory).compactMap {
            if case .memory(let s) = $0 { return s }
            return nil
        }
    }

    /// All valid Thermal samples currently in history, in chronological order.
    public func thermalHistory() -> [Sample<ThermalSample>] {
        readings(for: .thermal).compactMap {
            if case .thermal(let s) = $0 { return s }
            return nil
        }
    }

    /// All valid Fan samples currently in history, in chronological order.
    public func fanHistory() -> [Sample<FanSample>] {
        readings(for: .fan).compactMap {
            if case .fan(let s) = $0 { return s }
            return nil
        }
    }

    /// All valid GPU samples currently in history, in chronological order.
    public func gpuHistory() -> [Sample<GPUSample>] {
        readings(for: .gpu).compactMap {
            if case .gpu(let s) = $0 { return s }
            return nil
        }
    }

    /// All valid Network samples currently in history, in chronological order.
    public func networkHistory() -> [Sample<NetworkSample>] {
        readings(for: .network).compactMap {
            if case .network(let s) = $0 { return s }
            return nil
        }
    }

    /// Chronological rolling history of evaluated network connection status cells (oldest first, newest last).
    public func networkConnectionHistory() -> [ConnectionStatusPoint] {
        connectionStatusBuffer.elements
    }

    /// All valid Disk samples currently in history, in chronological order.
    public func diskHistory() -> [Sample<DiskSample>] {
        readings(for: .disk).compactMap {
            if case .disk(let s) = $0 { return s }
            return nil
        }
    }

    /// All valid Power samples currently in history, in chronological order.
    public func powerHistory() -> [Sample<PowerSample>] {
        readings(for: .power).compactMap {
            if case .power(let s) = $0 { return s }
            return nil
        }
    }

    // MARK: - Querying Scalar Trends (Task 7.6)

    /// Returns all timestamped points stored in the scalar buffer for a given series key.
    public func scalarPoints(for key: ScalarSeriesKey) -> [ScalarPoint] {
        scalarBuffers[key]?.elements ?? []
    }

    /// Returns the number of scalar points stored for a series key.
    public func scalarCount(for key: ScalarSeriesKey) -> Int {
        scalarBuffers[key]?.count ?? 0
    }

    /// Returns the elapsed time interval (in seconds) between the oldest and newest sample
    /// within the given time window (or full buffer if duration is nil).
    /// Returns 0 if there are fewer than 2 points.
    public func scalarTimeSpan(for key: ScalarSeriesKey, duration: TimeInterval? = nil) -> TimeInterval {
        guard let buffer = scalarBuffers[key] else { return 0 }
        let points = buffer.elements
        guard points.count >= 2, let newest = points.last?.timestamp else { return 0 }

        let oldest: Date
        if let duration = duration, duration > 0 {
            let cutoff = newest.addingTimeInterval(-duration)
            guard let firstInRange = points.first(where: { $0.timestamp > cutoff })?.timestamp else { return 0 }
            oldest = firstInRange
        } else {
            guard let first = points.first?.timestamp else { return 0 }
            oldest = first
        }

        return max(0, newest.timeIntervalSince(oldest))
    }

    /// Queries the scalar history for a given series key over a specified time window (duration in seconds),
    /// downsampled to at most `maxPoints` using spike-preserving bucket downsampling.
    public func scalarHistory(
        for key: ScalarSeriesKey,
        duration: TimeInterval? = nil,
        maxPoints: Int = 120
    ) -> [Double] {
        guard let buffer = scalarBuffers[key] else { return [] }
        let points = buffer.elements
        guard !points.isEmpty else { return [] }

        let filtered: [Double]
        if let duration = duration, duration > 0, let newest = points.last?.timestamp {
            let cutoff = newest.addingTimeInterval(-duration)
            filtered = points.filter { $0.timestamp > cutoff }.map(\.value)
        } else {
            filtered = points.map(\.value)
        }

        return Downsampler.downsampleSpikePreserving(filtered, targetCount: maxPoints)
    }

    // MARK: - Timestamped & Time-Aligned Queries (Task 8.5.2)

    /// Returns raw timestamped scalar points within `duration` seconds ending at `referenceDate`.
    /// Cutting against the requested `referenceDate` (rather than the newest sample) prevents
    /// 59–61 point window-count jitter when sampling intervals vary slightly (ADR 0010 / B8).
    public func timedScalarHistory(
        for key: ScalarSeriesKey,
        duration: TimeInterval,
        referenceDate: Date = Date()
    ) -> [ChartPoint] {
        let refEpoch = referenceDate.timeIntervalSince1970
        guard duration.isFinite, duration > 0.0, refEpoch.isFinite,
              let buffer = scalarBuffers[key] else {
            return []
        }

        let cutoff = refEpoch - duration
        return buffer.elements.compactMap { point in
            let t = point.timestamp.timeIntervalSince1970
            guard t > cutoff, t <= refEpoch, point.value.isFinite else { return nil }
            return ChartPoint(timestamp: t, value: point.value)
        }
    }

    /// Returns time-aligned `(min, max, mean)` envelope buckets within `duration` seconds
    /// ending at `referenceDate` using `Downsampler.alignedBuckets`.
    public func bucketedScalarHistory(
        for key: ScalarSeriesKey,
        duration: TimeInterval,
        bucketWidth: TimeInterval,
        referenceDate: Date = Date()
    ) -> [BucketPoint] {
        let refEpoch = referenceDate.timeIntervalSince1970
        guard duration.isFinite, duration > 0.0,
              bucketWidth.isFinite, bucketWidth > 0.0,
              refEpoch.isFinite,
              let buffer = scalarBuffers[key] else {
            return []
        }

        // The raw buffers hold minutes of samples; whole-minute buckets come from the 24 h series.
        if bucketWidth >= MinuteSeries.bucketSeconds {
            return minuteSeries[key]?.buckets(duration: duration, bucketWidth: bucketWidth, referenceDate: referenceDate) ?? []
        }

        let cutoff = refEpoch - duration
        let windowPoints = buffer.elements.filter { point in
            let t = point.timestamp.timeIntervalSince1970
            guard t <= refEpoch, point.value.isFinite else { return false }
            let bucketEnd = (floor(t / bucketWidth) + 1.0) * bucketWidth
            return bucketEnd > cutoff
        }
        guard !windowPoints.isEmpty else { return [] }

        return Downsampler.alignedBuckets(
            windowPoints,
            bucketWidth: bucketWidth,
            windowDuration: duration
        )
    }

    /// Queries two scalar series against a single shared `referenceDate` and aligns samples
    /// by timestamp for stacked or mirrored charts (CPU user/system, Network in/out, Disk read/write).
    public func timedDualScalarHistory(
        primary primaryKey: ScalarSeriesKey,
        secondary secondaryKey: ScalarSeriesKey,
        duration: TimeInterval,
        referenceDate: Date = Date()
    ) -> [DualChartPoint] {
        let primaryPoints = timedScalarHistory(
            for: primaryKey,
            duration: duration,
            referenceDate: referenceDate
        )
        let secondaryPoints = timedScalarHistory(
            for: secondaryKey,
            duration: duration,
            referenceDate: referenceDate
        )
        return Self.alignDualPoints(primary: primaryPoints, secondary: secondaryPoints)
    }

    /// One network interface's download (primary) and upload rates within `duration` seconds ending at `referenceDate`.
    public func timedInterfaceHistory(for name: String, duration: TimeInterval, referenceDate: Date = Date()) -> [DualChartPoint] {
        let end = referenceDate.timeIntervalSince1970
        return (interfaceBuffers[name]?.elements ?? []).filter {
            $0.timestamp > end - duration && $0.timestamp <= end && $0.primary.isFinite && $0.secondary.isFinite
        }
    }

    /// Queries two scalar series as time-aligned buckets against a single shared `referenceDate`
    /// and aligns matching epoch buckets by timestamp.
    public func bucketedDualScalarHistory(
        primary primaryKey: ScalarSeriesKey,
        secondary secondaryKey: ScalarSeriesKey,
        duration: TimeInterval,
        bucketWidth: TimeInterval,
        referenceDate: Date = Date()
    ) -> (primary: [BucketPoint], secondary: [BucketPoint]) {
        let primaryBuckets = bucketedScalarHistory(
            for: primaryKey,
            duration: duration,
            bucketWidth: bucketWidth,
            referenceDate: referenceDate
        )
        let secondaryBuckets = bucketedScalarHistory(
            for: secondaryKey,
            duration: duration,
            bucketWidth: bucketWidth,
            referenceDate: referenceDate
        )
        return Self.alignDualBuckets(primary: primaryBuckets, secondary: secondaryBuckets)
    }

    private static func alignDualPoints(
        primary: [ChartPoint],
        secondary: [ChartPoint],
        tolerance: TimeInterval = 1e-6
    ) -> [DualChartPoint] {
        guard !primary.isEmpty, !secondary.isEmpty else { return [] }
        let orderedPrimary = isChronological(primary) ? primary : primary.sorted { $0.timestamp < $1.timestamp }
        let orderedSecondary = isChronological(secondary) ? secondary : secondary.sorted { $0.timestamp < $1.timestamp }

        var aligned: [DualChartPoint] = []
        aligned.reserveCapacity(min(orderedPrimary.count, orderedSecondary.count))

        var i = 0
        var j = 0
        while i < orderedPrimary.count && j < orderedSecondary.count {
            let p = orderedPrimary[i]
            let s = orderedSecondary[j]
            let diff = p.timestamp - s.timestamp
            if abs(diff) <= tolerance {
                aligned.append(DualChartPoint(timestamp: p.timestamp, primary: p.value, secondary: s.value))
                i += 1
                j += 1
            } else if diff < 0 {
                i += 1
            } else {
                j += 1
            }
        }
        return aligned
    }

    private static func alignDualBuckets(
        primary: [BucketPoint],
        secondary: [BucketPoint],
        tolerance: TimeInterval = 1e-6
    ) -> (primary: [BucketPoint], secondary: [BucketPoint]) {
        guard !primary.isEmpty, !secondary.isEmpty else { return ([], []) }

        var alignedPrimary: [BucketPoint] = []
        var alignedSecondary: [BucketPoint] = []
        let capacity = min(primary.count, secondary.count)
        alignedPrimary.reserveCapacity(capacity)
        alignedSecondary.reserveCapacity(capacity)

        var i = 0
        var j = 0
        while i < primary.count && j < secondary.count {
            let p = primary[i]
            let s = secondary[j]
            let diff = p.timestamp - s.timestamp
            if abs(diff) <= tolerance {
                alignedPrimary.append(p)
                alignedSecondary.append(s)
                i += 1
                j += 1
            } else if diff < 0 {
                i += 1
            } else {
                j += 1
            }
        }
        return (alignedPrimary, alignedSecondary)
    }

    private static func isChronological(_ points: [ChartPoint]) -> Bool {
        !zip(points, points.dropFirst()).contains { $0.timestamp > $1.timestamp }
    }

    // MARK: - Resetting & Clearing

    /// Clears all readings stored for a specific category.
    public mutating func clear(category: MetricCategory) {
        buffers[category]?.clear()
        switch category {
        case .cpu:
            clearSeries(.cpuUser)
            clearSeries(.cpuSystem)
        case .memory:
            clearSeries(.memoryUsedPercent)
            clearSeries(.memoryPressure)
        case .gpu:
            clearSeries(.gpuUtilization)
            clearSeries(.gpuRenderer)
            clearSeries(.gpuTiler)
            gpuWattMinutes.clear()
        case .thermal:
            clearSeries(.thermalPeakCelsius)
            for part in Self.thermalParts { clearSeries(part.key) }
        case .fan:
            clearSeries(.fanMaxRPM)
        case .network:
            clearSeries(.networkInBytesPerSec)
            clearSeries(.networkOutBytesPerSec)
            clearSeries(.networkLatencyMs)
            interfaceBuffers = [:]
            connectionStatusBuffer.clear()
        case .disk:
            clearSeries(.diskReadBytesPerSec)
            clearSeries(.diskWriteBytesPerSec)
        case .power:
            clearSeries(.powerWatts)
            clearSeries(.powerChargePercent)
        }
    }

    /// Clears all readings across all categories.
    public mutating func clearAll() {
        for category in MetricCategory.allCases {
            buffers[category]?.clear()
        }
        for key in ScalarSeriesKey.allCases {
            clearSeries(key)
        }
        gpuWattMinutes.clear()
        interfaceBuffers = [:]
        connectionStatusBuffer.clear()
    }
}
