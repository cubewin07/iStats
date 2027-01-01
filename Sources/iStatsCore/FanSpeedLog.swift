import Foundation

/// The speed of each fan over the last quarter of an hour, in memory only (ADR 0006). The long history keeps only the
/// fastest fan.
public struct FanSpeedLog: Sendable, Equatable {
    public static let seconds: TimeInterval = 900
    /// Readings closer together than this are left out.
    static let spacing: TimeInterval = 5
    static let capacity = Int(seconds / spacing) + 10

    private var names: [String] = []
    private var fans: [RingBuffer<ChartPoint>] = []

    public init() {}

    public mutating func record(_ sample: FanSample, at date: Date) {
        // Other fans than before have nothing to do with the old speeds.
        if sample.fans.map(\.name) != names {
            names = sample.fans.map(\.name)
            fans = names.map { _ in RingBuffer(capacity: Self.capacity) }
        }
        let time = date.timeIntervalSince1970
        // A little less, because no reading is exactly on time.
        if let last = fans.first?.elements.last, time - last.timestamp < Self.spacing - 0.5 { return }
        for (index, fan) in sample.fans.enumerated() { fans[index].append(ChartPoint(timestamp: time, value: Double(fan.rpm))) }
    }

    /// Oldest first. A few are from just before the quarter of an hour, so that a line can begin at its edge.
    public func points(ofFan index: Int) -> [ChartPoint] { fans.indices.contains(index) ? fans[index].elements : [] }
}
