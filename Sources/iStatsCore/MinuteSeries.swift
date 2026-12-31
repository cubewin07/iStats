import Foundation

/// One-minute min/max/mean buckets covering the last 24 hours, in memory only (ADR 0006).
///
/// The raw scalar buffers hold minutes of samples; this keeps the 1 h and 24 h ranges
/// for about 1,440 small values per series.
public struct MinuteSeries: Sendable, Equatable {
    public static let bucketSeconds: TimeInterval = 60
    public static let capacity = 24 * 60

    private var closed: RingBuffer<BucketPoint>
    private var openIndex: Int?
    private var openMin = 0.0
    private var openMax = 0.0
    private var openSum = 0.0
    private var openCount = 0

    /// - Parameter minutes: How many to keep. A day, unless less is ever shown.
    public init(minutes: Int = MinuteSeries.capacity) {
        closed = RingBuffer(capacity: minutes)
    }

    /// Adds a sample. Samples older than the open minute are ignored.
    public mutating func add(timestamp: TimeInterval, value: Double) {
        guard value.isFinite, timestamp.isFinite else { return }
        let index = Int((timestamp / Self.bucketSeconds).rounded(.down))
        if let openIndex {
            if index < openIndex { return }
            if index > openIndex {
                if let point = openPoint { closed.append(point) }
                openCount = 0
            }
        }
        openIndex = index
        openMin = openCount == 0 ? value : min(openMin, value)
        openMax = openCount == 0 ? value : max(openMax, value)
        openSum = openCount == 0 ? value : openSum + value
        openCount += 1
    }

    private var openPoint: BucketPoint? {
        guard let openIndex, openCount > 0 else { return nil }
        return BucketPoint(
            timestamp: (Double(openIndex) + 0.5) * Self.bucketSeconds,
            min: openMin,
            max: openMax,
            mean: openSum / Double(openCount)
        )
    }

    /// Buckets inside the last `duration` seconds, merged into `bucketWidth`-wide groups.
    public func buckets(duration: TimeInterval, bucketWidth: TimeInterval, referenceDate: Date = Date()) -> [BucketPoint] {
        let reference = referenceDate.timeIntervalSince1970
        let width = max(Self.bucketSeconds, bucketWidth)
        guard duration > 0, reference.isFinite else { return [] }
        var all = closed.elements
        if let openPoint { all.append(openPoint) }

        var result: [BucketPoint] = []
        var group: [BucketPoint] = []
        var groupIndex = 0
        func flush() {
            guard let low = group.map(\.min).min(), let high = group.map(\.max).max() else { return }
            let mean = group.reduce(0) { $0 + $1.mean } / Double(group.count)
            // The newest bucket is still filling, so its middle can lie in the future.
            result.append(BucketPoint(timestamp: Swift.min(reference, (Double(groupIndex) + 0.5) * width), min: low, max: high, mean: mean))
            group.removeAll(keepingCapacity: true)
        }
        for point in all where point.timestamp > reference - duration {
            let index = Int((point.timestamp / width).rounded(.down))
            if index != groupIndex { flush(); groupIndex = index }
            group.append(point)
        }
        flush()
        return result
    }

    public mutating func clear() {
        self = MinuteSeries(minutes: closed.capacity)
    }
}
