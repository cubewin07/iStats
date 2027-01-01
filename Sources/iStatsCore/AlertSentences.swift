import Foundation

/// What Settings says about a limit, before anybody has to wait for an alert.
extension PanelSentences {
    /// How often the rule would have spoken up, such as "Would have told you once in the last hour."
    /// - Parameter isByPressure: Memory was never past the limit, but macOS called it tight, which counts as well.
    public static func replay(_ replay: AlertReplay?, isByPressure: Bool = false) -> String {
        let least = Int(AlertReplay.minimumSeconds / 60)
        guard let replay, replay.hasEnoughReadings else {
            let minutes = Int((replay?.measuredSeconds ?? 0) / 60)
            let has = minutes < 1 ? "hardly any readings yet" : minutes == 1 ? "a minute of readings" : "\(minutes) minutes of readings"
            return "iStats has \(has). After \(least) minutes it can tell how often."
        }
        let time = during(replay.measuredSeconds)
        guard !replay.firings.isEmpty else {
            // A short peak does not show in the average of its minute.
            return "Would \(replay.isGuess ? "probably " : "")have stayed quiet \(time.replacingOccurrences(of: "in the", with: "for the"))."
        }
        let count = replay.firings.count == 1 ? "once" : "\(replay.firings.count) times"
        let words = "Would have told you \(replay.isGuess ? "about " : "")\(count) \(time)"
        return isByPressure ? "\(words), when macOS called memory tight." : "\(words)."
    }

    /// Where a disk stands now. Nil means that it was not read, such as a drive that is not connected.
    public static func diskAgainst(limit: Double, volume: VolumeCapacity?, standard: Units.ByteUnitStandard) -> String {
        guard let volume, volume.total > 0 else { return "This disk is not connected, or was not read yet." }
        let left = limit / 100 * Double(volume.total) - Double(volume.used)
        guard left > 0 else { return "\(volume.name) is past it now." }
        return "\(volume.name) is below it, with \(Units.formatBytes(UInt64(left), standard: standard, fractionDigits: 0)) to go."
    }

    /// When the battery reaches the limit.
    /// - Parameters:
    ///   - forecast: On battery power the one for now, and with a charger the one for unplugging it now.
    ///   - clock: Writes a time of day.
    public static func batteryAgainst(
        limit: Double, charge: Double?, isPlugged: Bool, forecast: BatteryForecast?, clock: (Date) -> String
    ) -> String {
        guard let charge else { return "The battery was not read yet." }
        guard charge > limit else { return isPlugged ? "It is below that, but a charger is connected." : "It is there now." }
        guard let date = forecast?.date(atCharge: limit) else {
            return isPlugged ? "Stays quiet while a charger is connected." : "After a few more readings iStats can tell when that is."
        }
        return "\(isPlugged ? "If you unplug now" : "At this pace"), that is around \(clock(date))."
    }
}

extension BatteryForecast {
    /// When a lower charge is reached. Nil for one that is not below the present one.
    public func date(atCharge percent: Double) -> Date? {
        guard percent >= 0, percent < chargePercent else { return nil }
        return date.addingTimeInterval(timeToEmpty * (1 - percent / chargePercent))
    }
}
