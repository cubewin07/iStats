import Foundation

/// Average clock of a CPU cluster from how long it sat in each performance state.
public enum ClusterFrequency {
    /// - Parameters:
    ///   - residencies: time in each state. Idle states come first and have no frequency.
    ///   - frequenciesKHz: one clock per active state, matching the tail of `residencies`.
    /// - Returns: the mean clock while running, or nil if the cluster never ran or the tables disagree.
    public static func averageHz(residencies: [Int64], frequenciesKHz: [UInt32]) -> UInt64? {
        let idleStates = residencies.count - frequenciesKHz.count
        guard idleStates >= 0, !frequenciesKHz.isEmpty else { return nil }
        var weighted = 0.0
        var total = 0.0
        for (residency, frequency) in zip(residencies.dropFirst(idleStates), frequenciesKHz) where residency > 0 {
            weighted += Double(residency) * Double(frequency)
            total += Double(residency)
        }
        guard total > 0 else { return nil }
        return UInt64(weighted / total * 1_000)
    }
}
