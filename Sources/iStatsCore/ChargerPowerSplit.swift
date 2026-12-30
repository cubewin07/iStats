import Foundation

/// Where the charger's power goes. Exists only if the readings agree with each other.
public struct ChargerPowerSplit: Sendable, Equatable {
    /// Beyond this share of the arriving power, the readings contradict each other (task 10.15).
    /// They do not come from exactly the same moment, so small differences are normal.
    public static let largestDisagreement = 0.10

    /// What the Mac itself uses.
    public let macWatts: Double
    /// Positive into the battery, negative out of it while the battery helps.
    public let batteryWatts: Double

    /// Nil if a value is missing or impossible, if nothing arrives, or if the readings disagree.
    /// Then show the arriving watts alone.
    public init?(_ charger: ChargerReading) {
        guard let arriving = charger.arrivingWatts, arriving.isFinite, arriving > 0,
              let mac = charger.macWatts, mac.isFinite, mac >= 0,
              let battery = charger.batteryWatts, battery.isFinite,
              abs(arriving - (mac + battery)) <= arriving * Self.largestDisagreement
        else { return nil }
        macWatts = mac
        batteryWatts = battery
    }
}

public extension ChargerReading {
    var split: ChargerPowerSplit? { ChargerPowerSplit(self) }
}
