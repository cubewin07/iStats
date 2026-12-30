import Foundation

/// How long the battery lasts if the Mac keeps using what it uses now.
///
/// Everything here is an estimate, so the interface says "about". Where there is nothing to estimate from, or the
/// Mac is not running on its battery, there is no forecast at all.
public struct BatteryForecast: Sendable, Equatable {
    /// Long enough to smooth over a busy moment, short enough to follow a change of work.
    public static let averagingSeconds: TimeInterval = 300
    /// A Mac in use never draws less. Below this the reading is wrong, or the answer would be days.
    public static let minimumDrawWatts = 1.0
    /// Taking away nearly everything the Mac uses would promise a battery life nobody gets.
    public static let largestRemovableShare = 0.9
    /// Reading at the longest interval, once a minute, counts in full. More time than that was not measured.
    static let longestReadingSeconds: TimeInterval = 60

    /// Energy left in the battery.
    public let energyWattHours: Double
    /// What the Mac uses, averaged.
    public let drawWatts: Double
    public let chargePercent: Double
    /// The moment the forecast starts from.
    public let date: Date

    public init?(energyWattHours: Double, drawWatts: Double, chargePercent: Double, date: Date) {
        guard energyWattHours.isFinite, energyWattHours > 0,
              drawWatts.isFinite, drawWatts >= Self.minimumDrawWatts,
              chargePercent > 0, chargePercent <= 100 else { return nil }
        self.energyWattHours = energyWattHours
        self.drawWatts = drawWatts
        self.chargePercent = chargePercent
        self.date = date
    }

    /// The forecast on battery power. Nil while a charger is connected.
    /// - Parameters:
    ///   - draws: The Mac's use in watts, such as the `powerWatts` series.
    ///   - unplugged: When the charger was removed, if known. Earlier readings are left out, because some Macs
    ///     then report what goes into the battery instead.
    public init?(sample: PowerSample, draws: [ChartPoint], unplugged: Date? = nil, at date: Date) {
        guard sample.state == .discharging else { return nil }
        self.init(sample: sample, chargePercent: sample.charge, draws: draws, since: unplugged, at: date)
    }

    /// The forecast for pulling the charger out at a certain charge, which is the current one if left out.
    /// Nil while the Mac already runs on its battery.
    public static func ifUnplugged(
        sample: PowerSample, chargePercent: Double? = nil, draws: [ChartPoint], at date: Date
    ) -> BatteryForecast? {
        guard [.charging, .charged, .acConnected].contains(sample.state) else { return nil }
        return BatteryForecast(
            sample: sample, chargePercent: chargePercent ?? sample.charge, draws: draws, since: nil, at: date
        )
    }

    private init?(sample: PowerSample, chargePercent: Double?, draws: [ChartPoint], since: Date?, at date: Date) {
        guard sample.hasBattery, let chargePercent,
              let full = Self.fullWattHours(of: sample),
              let draw = Self.averageDraw(draws, since: since, at: date) else { return nil }
        self.init(
            energyWattHours: full * chargePercent / 100, drawWatts: draw, chargePercent: chargePercent, date: date
        )
    }

    // MARK: - Results

    public var timeToEmpty: TimeInterval { energyWattHours / drawWatts * 3600 }

    public var emptyDate: Date { date.addingTimeInterval(timeToEmpty) }

    /// The dotted line, from the current charge to empty.
    public var line: [ChartPoint] {
        [
            ChartPoint(timestamp: date.timeIntervalSince1970, value: chargePercent),
            ChartPoint(timestamp: emptyDate.timeIntervalSince1970, value: 0)
        ]
    }

    /// The expected charge at a later moment. Nil for the past, which was measured.
    public func charge(at moment: Date) -> Double? {
        let elapsed = moment.timeIntervalSince(date)
        guard elapsed.isFinite, elapsed >= 0 else { return nil }
        return max(0, chargePercent * (1 - elapsed / timeToEmpty))
    }

    /// The forecast with some of the use gone. For several apps, pass their watts added up: gains do not add up.
    public func removing(watts: Double) -> BatteryForecast? {
        guard watts.isFinite, watts > 0, watts <= drawWatts * Self.largestRemovableShare else { return nil }
        return BatteryForecast(
            energyWattHours: energyWattHours, drawWatts: drawWatts - watts, chargePercent: chargePercent, date: date
        )
    }

    /// How much longer the battery lasts with some of the use gone.
    public func timeGained(byRemoving watts: Double) -> TimeInterval? {
        removing(watts: watts).map { $0.timeToEmpty - timeToEmpty }
    }

    // MARK: - Charging

    /// Time until full at the current pace. Charging slows down towards the end, so it takes at least this long.
    /// - Parameter batteryWatts: What goes into the battery, if the charger reports it; else volts times amps.
    public static func timeToFull(sample: PowerSample, batteryWatts: Double? = nil) -> TimeInterval? {
        guard sample.hasBattery, sample.state == .charging,
              let charge = sample.charge, charge >= 0, charge < 100,
              let full = fullWattHours(of: sample) else { return nil }
        var measured: Double?
        if let volts = sample.voltageVolts, let milliamps = sample.amperageMilliAmps {
            measured = volts * milliamps / 1000
        }
        guard let watts = batteryWatts ?? measured, watts.isFinite, watts >= minimumDrawWatts else { return nil }
        return full * (100 - charge) / 100 / watts * 3600
    }

    // MARK: - Inputs

    /// What the battery holds when full.
    static func fullWattHours(of sample: PowerSample) -> Double? {
        guard let capacity = sample.currentMaxCapacity, capacity > 0,
              let volts = sample.voltageVolts, volts.isFinite, volts > 0 else { return nil }
        return Double(capacity) / 1000 * volts
    }

    /// The average over the last five minutes. Each reading counts for the time since the one before it,
    /// because an open panel reads more often.
    static func averageDraw(_ draws: [ChartPoint], since: Date?, at date: Date) -> Double? {
        let end = date.timeIntervalSince1970
        let start = max(end - averagingSeconds, since?.timeIntervalSince1970 ?? -.infinity)
        let points = draws
            .filter { $0.timestamp > start && $0.timestamp <= end && $0.value.isFinite && $0.value > 0 }
            .sorted { $0.timestamp < $1.timestamp }
        guard let first = points.first else { return nil }
        guard points.count > 1 else { return first.value }

        var energy = 0.0
        var seconds = 0.0
        for (previous, point) in zip(points, points.dropFirst()) {
            let covered = min(point.timestamp - previous.timestamp, longestReadingSeconds)
            energy += point.value * covered
            seconds += covered
        }
        return seconds > 0 ? energy / seconds : first.value
    }
}
