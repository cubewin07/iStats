import Foundation

/// Finds the temperature and fan readings that belong together and teaches them to one `FanCurve`.
/// The two are read separately, and the fans often answer first.
public struct FanCurveFeed: Sendable, Equatable {
    /// Readings of one round start within milliseconds of each other, and rounds are at least half a second apart.
    /// Anything further apart belongs to different rounds.
    static let longestGap: TimeInterval = 0.25

    public private(set) var curve = FanCurve()
    /// The heat that the fans answer: that of the hottest sensor over the last minute.
    public private(set) var heat = SteadyHeat()
    private var usedThermal: Date?
    private var usedFan: Date?

    public init() {}

    /// Call with the latest readings whenever one of them is new. Each reading counts once.
    /// Without a fan or a temperature nothing is learned, and neither is anything before the heat has lasted a minute.
    public mutating func record(thermal: Sample<ThermalSample>?, fan: Sample<FanSample>?) {
        if let thermal, thermal.availability.isAvailable, let celsius = thermal.value.peakTemperatureCelsius { heat.record(celsius, at: thermal.timestamp) }
        guard let thermal, let fan, thermal.availability.isAvailable, fan.availability.isAvailable,
              thermal.timestamp != usedThermal, fan.timestamp != usedFan,
              abs(thermal.timestamp.timeIntervalSince(fan.timestamp)) <= Self.longestGap,
              thermal.value.peakTemperatureCelsius != nil,
              let rpm = fan.value.fans.map(\.rpm).max()
        else { return }
        usedThermal = thermal.timestamp
        usedFan = fan.timestamp
        guard heat.isSettled, heat.date == thermal.timestamp, let celsius = heat.celsius else { return }
        curve.record(celsius: celsius, rpm: Double(rpm), at: thermal.timestamp)
    }
}
