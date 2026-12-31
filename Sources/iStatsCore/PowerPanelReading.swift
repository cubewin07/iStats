import Foundation

// What the Battery panel, and the Power panel of a Mac without a battery, work out of the stored readings.

/// The lowest and highest use of the day, and how much of the day that covers (`design.md` §8, "Words for time").
public struct PowerDay: Sendable, Equatable {
    public let range: ClosedRange<Double>
    /// Nil if iStats has been reading since midnight; then the words are "today".
    public let since: Date?

    public init(range: ClosedRange<Double>, since: Date? = nil) {
        self.range = range
        self.since = since
    }

    /// - Parameters:
    ///   - minutes: One bucket a minute over the last 24 hours, oldest first. One from before midnight shows that iStats was running then.
    ///   - latest: The reading on show, which must lie inside the range.
    public init?(minutes: [BucketPoint], latest: Double?, at date: Date, calendar: Calendar = .current) {
        let midnight = calendar.startOfDay(for: date).timeIntervalSince1970
        // A bucket carries the middle of its minute.
        func start(_ bucket: BucketPoint) -> TimeInterval { bucket.timestamp - MinuteSeries.bucketSeconds / 2 }
        let today = minutes.filter { start($0) >= midnight && $0.timestamp <= date.timeIntervalSince1970 && $0.min.isFinite && $0.max.isFinite }
        let latest = latest.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        guard let low = (today.map(\.min) + [latest].compactMap { $0 }).min(),
              let high = (today.map(\.max) + [latest].compactMap { $0 }).max() else { return nil }
        range = low...high
        let wasRunning = minutes.first.map { start($0) < midnight + MinuteSeries.bucketSeconds } ?? false
        since = wasRunning ? nil : Date(timeIntervalSince1970: today.first.map { min(start($0), date.timeIntervalSince1970) } ?? date.timeIntervalSince1970)
    }

    /// "today", or "since 09:12".
    public func words(clock: (Date) -> String) -> String { since.map { "since \(clock($0))" } ?? "today" }
}

public enum BatteryDay {
    /// The same limit as `PowerSampler` uses for a full battery.
    static let fullPercent = 99.0

    /// Since when the battery has been full. Nil if it is not full, or if it was already when the readings began.
    /// - Parameters:
    ///   - charges: The charge in percent, oldest first.
    ///   - pluggedInAt: The battery is not called full for the time before the charger came.
    public static func fullSince(_ charges: [ChartPoint], pluggedInAt: Date?, longestGap: TimeInterval) -> Date? {
        guard let last = charges.last, last.value >= fullPercent else { return nil }
        var first = last
        for point in charges.dropLast().reversed() {
            if let pluggedInAt, point.timestamp < pluggedInAt.timeIntervalSince1970 { return pluggedInAt }
            guard point.value >= fullPercent else { return Date(timeIntervalSince1970: first.timestamp) }
            // Nobody knows what happened in a gap.
            guard first.timestamp - point.timestamp <= longestGap else { return nil }
            first = point
        }
        return pluggedInAt.flatMap { $0.timeIntervalSince1970 >= first.timestamp ? $0 : nil }
    }
}

public extension AppHistory {
    /// The processor power of each app in watts, by `AppUsage.id`, averaged over the last minutes as `BatteryForecast` averages the Mac's.
    /// A minute in which an app was not seen counts as no use.
    func averageWatts(over seconds: TimeInterval = BatteryForecast.averagingSeconds, at date: Date) -> [String: Double] {
        let moments = AppGrid(apps: apps, reading: .processorPower, span: .hour, at: date).moments
            .filter { $0.timestamp > date.timeIntervalSince1970 - seconds }
        let measured = moments.reduce(0) { $0 + $1.seconds }
        guard measured > 0 else { return [:] }
        var sums: [String: Double] = [:]
        for moment in moments {
            for (id, watts) in moment.values { sums[id, default: 0] += watts * moment.seconds }
        }
        return sums.mapValues { $0 / measured }
    }

    /// The processor power of all kept apps together, one average a minute over the last hour, oldest first.
    func minuteWatts(at date: Date) -> [ChartPoint] {
        AppGrid(apps: apps, reading: .processorPower, span: .hour, at: date).moments
            .map { ChartPoint(timestamp: $0.timestamp, value: $0.values.values.reduce(0, +)) }
    }

    /// The processor power of each app in one minute, by `AppUsage.id`.
    func watts(inMinuteOf moment: TimeInterval, at date: Date) -> [String: Double] {
        func minute(_ time: TimeInterval) -> TimeInterval { (time / 60).rounded(.down) }
        return AppGrid(apps: apps, reading: .processorPower, span: .hour, at: date).moments.first { minute($0.timestamp) == minute(moment) }?.values ?? [:]
    }
}

public extension PowerMoment {
    /// The last hour from the averages kept for each minute, oldest first. The minute that is going on is left out.
    static func hour(totals: [BucketPoint], cpu: [ChartPoint], gpu: [BucketPoint], at date: Date) -> [PowerMoment] {
        func minute(_ time: TimeInterval) -> Int { Int((time / 60).rounded(.down)) }
        let apps = Dictionary(cpu.map { (minute($0.timestamp), $0.value) }, uniquingKeysWith: { _, last in last })
        let graphics = Dictionary(gpu.map { (minute($0.timestamp), $0.mean) }, uniquingKeysWith: { _, last in last })
        let now = minute(date.timeIntervalSince1970)
        return totals.compactMap { bucket in
            let minute = minute(bucket.timestamp)
            return minute < now ? PowerMoment(timestamp: bucket.timestamp, total: bucket.mean, cpu: apps[minute], gpu: graphics[minute]) : nil
        }
    }
}

// MARK: - What quitting buys

/// The apps whose end would make the battery last longer. A minimum: their graphics are not counted (ADR 0019), and
/// everything else is taken to stay as it is.
public struct QuitGains: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public let app: AppUsage
        /// Processor power, averaged like the forecast.
        public let watts: Double
        /// How much longer the battery lasts without this app alone.
        public let seconds: TimeInterval
        public var id: String { app.key }
        /// Quitting it buys more than the number says.
        public var usesMuchGraphics: Bool { app.gpuPercent >= QuitGains.muchGraphicsPercent }
    }

    /// As many as on the board.
    public static let shownApps = 3
    /// Not worth quitting an app for.
    public static let leastSeconds: TimeInterval = 5 * 60
    /// A tenth of the graphics chip draws about as much as a busy app.
    public static let muchGraphicsPercent = 10.0

    /// What the Mac does now.
    public let forecast: BatteryForecast
    /// Largest first.
    public let rows: [Row]
    /// Those that are taken out, in the order of `rows`.
    public let selected: [Row]
    /// Nil if nothing is taken out.
    public let without: BatteryForecast?

    /// - Parameters:
    ///   - averages: From `AppHistory.averageWatts`, by `AppUsage.id`.
    ///   - selection: `AppUsage.key` of the apps to take out. They stay in the list while they run.
    ///   - ownPID: iStats never offers to quit itself.
    public init(forecast: BatteryForecast, apps: [AppUsage], averages: [String: Double], selection: Set<String>, ownPID: Int32) {
        self.forecast = forecast
        let all = apps.compactMap { app -> Row? in
            guard AppQuitPolicy.refusal(for: app, ownPID: ownPID) == nil else { return nil }
            let watts = averages.isEmpty ? app.energyWatts : averages[app.id] ?? 0
            return forecast.timeGained(byRemoving: watts).map { Row(app: app, watts: watts, seconds: $0) }
        }.sorted { $0.watts != $1.watts ? $0.watts > $1.watts : $0.id < $1.id }
        let worthIt = all.filter { $0.seconds >= Self.leastSeconds }.prefix(Self.shownApps).map(\.id)
        let rows = all.filter { worthIt.contains($0.id) || selection.contains($0.id) }
        self.rows = rows
        let chosen = rows.filter { selection.contains($0.id) }
        // Together: gains do not add up.
        without = chosen.isEmpty ? nil : forecast.removing(watts: chosen.reduce(0) { $0 + $1.watts })
        selected = without == nil ? [] : chosen
    }

    /// False if the apps together are nearly all the Mac uses, for which there is no honest forecast.
    public func canAdd(_ row: Row) -> Bool {
        forecast.removing(watts: selected.filter { $0.id != row.id }.reduce(row.watts) { $0 + $1.watts }) != nil
    }
}

// MARK: - While plugged in

/// How long the battery would last without the charger.
public struct UnpluggedOutlook: Sendable, Equatable {
    public enum Moment: Sendable, Equatable {
        case now
        case later(Date)
        case whenFull(Date)
        /// With the work of the busiest minute of the last hour, and the app behind it if there is one.
        case busy(app: String?, at: Date)
    }

    public struct Row: Sendable, Equatable {
        public let moment: Moment
        public let chargePercent: Double
        public let watts: Double
        public let emptyDate: Date
        /// From the moment on.
        public let seconds: TimeInterval
    }

    /// The first is now.
    public let rows: [Row]

    /// Nil without a forecast.
    /// - Parameters:
    ///   - now: From `BatteryForecast.ifUnplugged`.
    ///   - ahead: How the charge goes on while the charger stays.
    ///   - peak: The busiest minute of the last hour.
    public init?(
        now: BatteryForecast?, ahead: ChargeAhead, peak: (watts: Double, app: String?, date: Date)? = nil, timeZone: TimeZone = .current
    ) {
        guard let now else { return nil }
        func row(_ moment: Moment, at date: Date, charge: Double, watts: Double) -> Row? {
            BatteryForecast(energyWattHours: now.energyWattHours * charge / now.chargePercent, drawWatts: watts, chargePercent: charge, date: date)
                .map { Row(moment: moment, chargePercent: charge, watts: watts, emptyDate: $0.emptyDate, seconds: $0.timeToEmpty) }
        }
        var rows = [row(.now, at: now.date, charge: now.chargePercent, watts: now.drawWatts)]
        switch ahead {
        case .fills(let full):
            if let later = Self.roundTime(between: now.date, and: full, timeZone: timeZone), let charge = ahead.charge(at: later, now: now.date, charge: now.chargePercent) {
                rows.append(row(.later(later), at: later, charge: charge, watts: now.drawWatts))
            }
            rows.append(row(.whenFull(full), at: full, charge: 100, watts: now.drawWatts))
        case .stays:
            if let peak, peak.watts >= now.drawWatts * Self.busyFactor {
                rows.append(row(.busy(app: peak.app, at: peak.date), at: now.date, charge: now.chargePercent, watts: peak.watts))
            }
        case .empties, .unknown: break
        }
        self.rows = rows.compactMap { $0 }
    }

    /// Less than this over now is the same work.
    static let busyFactor = 1.25
    /// So close to now, or to full, a row says nothing new.
    static let apart: TimeInterval = 15 * 60

    /// The first full or half hour in between.
    static func roundTime(between start: Date, and end: Date, timeZone: TimeZone) -> Date? {
        let shift = Double(timeZone.secondsFromGMT(for: start))
        let next = (((start.timeIntervalSince1970 + apart + shift) / 1800).rounded(.up)) * 1800 - shift
        let date = Date(timeIntervalSince1970: next)
        return end.timeIntervalSince(date) >= apart ? date : nil
    }

    /// The app that used more in the busiest minute than now, if it explains at least half of the difference.
    public static func appBehind(peak: [String: Double], now: [String: Double], difference: Double) -> String? {
        guard difference > 0, let most = peak.max(by: { ($0.value - (now[$0.key] ?? 0), $1.key) < ($1.value - (now[$1.key] ?? 0), $0.key) }),
              most.value - (now[most.key] ?? 0) >= difference / 2 else { return nil }
        return most.key
    }
}

/// What makes a charger that is too weak enough again.
public enum WeakChargerHelp {
    /// USB-C chargers that are sold.
    static let sizes = [30.0, 45, 60, 65, 70, 96, 100, 140]
    /// Of its size, a charger gives about this much.
    static let usableShare = 0.95

    /// The smallest usual charger that carries this Mac.
    public static func size(forMacWatts watts: Double, current: Double?) -> Double? {
        guard watts.isFinite, watts > 0 else { return nil }
        return sizes.first { $0 * usableShare > watts && $0 > current ?? 0 }
    }
}
