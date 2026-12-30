import Foundation

/// What the Mac's power is used for, as parts of one bar. A part that is unknown belongs to the rest.
public struct PowerShares: Equatable, Sendable {
    public let cpuWatts: Double?
    public let gpuWatts: Double?
    public let restWatts: Double
    public let totalWatts: Double

    /// Nil without a total. If the parts are more than the total, they were read at another moment: both get smaller.
    public init?(total: Double?, cpu: Double? = nil, gpu: Double? = nil) {
        guard let total, total.isFinite, total > 0 else { return nil }
        func usable(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
        let cpu = usable(cpu), gpu = usable(gpu)
        let known = (cpu ?? 0) + (gpu ?? 0)
        let fit = known > total ? total / known : 1
        cpuWatts = cpu.map { $0 * fit }
        gpuWatts = gpu.map { $0 * fit }
        restWatts = max(0, total - known * fit)
        totalWatts = total
    }

    public struct Segment: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case cpu, gpu, rest }
        public let kind: Kind
        public let x: Double
        public let width: Double
    }

    /// The parts that can be seen in a bar of this width.
    public func segments(width: Double, gap: Double = 2) -> [Segment] {
        let parts: [(Segment.Kind, Double)] = [(.cpu, cpuWatts ?? 0), (.gpu, gpuWatts ?? 0), (.rest, restWatts)]
            .filter { $0.1 / totalWatts * width >= 0.5 }
        let sum = parts.reduce(0) { $0 + $1.1 }
        let room = max(0, width - gap * Double(parts.count - 1))
        var x = 0.0
        return parts.map { kind, watts in
            defer { x += watts / sum * room + gap }
            return Segment(kind: kind, x: x, width: watts / sum * room)
        }
    }
}
