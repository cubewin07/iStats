import Foundation

/// Finds the temperature and fan readings that belong together and teaches them to one `FanCurve`.
/// The two are read separately, and the fans often answer first.
public struct FanCurveFeed: Sendable, Equatable {
    /// Readings of one round start within milliseconds of each other, and rounds are at least half a second apart.
    /// Anything further apart belongs to different rounds.
    static let longestGap: TimeInterval = 0.25

    public private(set) var curve = FanCurve()
    private var usedThermal: Date?
    private var usedFan: Date?

    public init() {}

    /// Call with the latest readings whenever one of them is new. Each reading counts once.
    /// Without a fan or a temperature nothing is learned.
    public mutating func record(thermal: Sample<ThermalSample>?, fan: Sample<FanSample>?) {
        guard let thermal, let fan, thermal.availability.isAvailable, fan.availability.isAvailable,
              thermal.timestamp != usedThermal, fan.timestamp != usedFan,
              abs(thermal.timestamp.timeIntervalSince(fan.timestamp)) <= Self.longestGap,
              let celsius = thermal.value.peakTemperatureCelsius,
              let rpm = fan.value.fans.map(\.rpm).max()
        else { return }
        usedThermal = thermal.timestamp
        usedFan = fan.timestamp
        curve.record(celsius: celsius, rpm: Double(rpm), at: thermal.timestamp)
    }
}
