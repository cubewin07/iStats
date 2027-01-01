import Foundation

/// The sentences of the Cutaway panels. `PanelHeadline` has the short labels of the older panels.
///
/// A sentence is nil when the reading it needs is missing. Estimates say "about", and things that happened
/// together "around the same time".
public enum PanelSentences {

    // MARK: - Overview

    /// The latest readings of the parts being watched. Leave out a reading that failed.
    public struct Readings: Sendable {
        public var cpu: CPUSample?
        public var memory: MemorySample?
        public var thermal: ThermalSample?
        public var fan: FanSample?
        public var gpu: GPUSample?
        public var network: NetworkSample?
        public var disk: DiskSample?
        public var power: PowerSample?

        public init(
            cpu: CPUSample? = nil, memory: MemorySample? = nil, thermal: ThermalSample? = nil, fan: FanSample? = nil,
            gpu: GPUSample? = nil, network: NetworkSample? = nil, disk: DiskSample? = nil, power: PowerSample? = nil
        ) {
            self.cpu = cpu
            self.memory = memory
            self.thermal = thermal
            self.fan = fan
            self.gpu = gpu
            self.network = network
            self.disk = disk
            self.power = power
        }

        func has(_ category: MetricCategory) -> Bool {
            switch category {
            case .cpu: return cpu != nil
            case .memory: return memory != nil
            case .thermal: return thermal?.peakTemperatureCelsius != nil
            case .fan: return fan != nil
            case .gpu: return gpu?.utilization != nil
            case .network: return network != nil
            case .disk: return disk.map { !$0.volumes.isEmpty } ?? false
            // The part of a Mac without a battery shows what the Mac uses.
            case .power: return power.map { ($0.hasBattery ? $0.charge : $0.powerDrawWatts ?? $0.systemWatts) != nil } ?? false
            }
        }
    }

    public struct Overview: Sendable, Equatable {
        public struct Piece: Sendable, Equatable {
            public let text: String
            /// Part of the first sentence, which stands out.
            public let isLead: Bool
            /// These words open the panel of `category`.
            public let isLink: Bool

            init(_ text: String, isLead: Bool = false, isLink: Bool = false) {
                self.text = text
                self.isLead = isLead
                self.isLink = isLink
            }
        }

        public let pieces: [Piece]
        /// The panel that explains the problem.
        public let category: MetricCategory?
        public let level: StatusLevel

        public var text: String { pieces.map(\.text).joined() }
        public var link: String? { pieces.first(where: \.isLink)?.text }
    }

    private struct Problem {
        let category: MetricCategory
        let level: StatusLevel
        /// Before the words that link to the panel.
        var before = ""
        let subject: String
        let rest: String
        /// A nearly full drive slows nothing down, so everything else can still run well.
        var isAboutSpace = false
        /// A second sentence, if there is room for it.
        var more: String?
    }

    /// The most serious problem, or that all is well. Never "well" while a reading is missing or an alert goes on.
    /// - Parameters:
    ///   - waiting: Watched parts whose first reading has not arrived yet.
    ///   - alerts: Alerts that go on now. One that says the same as a problem found here is not told twice.
    ///   - isChargerTooWeak: The battery has been helping for a while (`ChargerVerdict.tooWeak`).
    public static func overview(
        _ readings: Readings, watching: Set<MetricCategory>, waiting: Set<MetricCategory> = [], alerts: [AlertRecord] = [],
        isChargerTooWeak: Bool = false, isPaused: Bool = false
    ) -> Overview {
        func plain(_ lead: String, _ rest: String = "") -> Overview {
            Overview(pieces: [.init(lead, isLead: true)] + (rest.isEmpty ? [] : [.init(" " + rest)]), category: nil, level: .fine)
        }
        if isPaused { return plain("Paused.", "These are the last readings.") }
        guard !watching.isEmpty else { return plain("Nothing is being watched.") }

        let watched = MetricCategory.allCases.filter(watching.contains)
        let missing = watched.filter { !readings.has($0) }, late = missing.filter(waiting.contains), failed = missing.filter { !waiting.contains($0) }
        guard missing.count < watched.count else { return plain(late.isEmpty ? "No readings right now." : "Taking the first reading.") }

        var found = watched.flatMap { Self.problems(in: $0, readings) }
        if isChargerTooWeak, watching.contains(.power) {
            found.append(Problem(category: .power, level: .warning, before: "Your ", subject: "charger", rest: " is too weak.", more: "The battery is helping."))
        }
        // Your own limits can be lower than those of iStats.
        for alert in alerts where alert.isActive && !alert.kind.severity.isQuiet && watching.contains(alert.kind.category) {
            guard !found.contains(where: { $0.category == alert.kind.category }) else { continue }
            found.append(Problem(category: alert.kind.category, level: alert.kind.severity, subject: alert.condition, rest: "."))
        }
        // Swift's sort does not promise to keep the order of equals, so the place decides.
        let problems = found.enumerated().sorted { ($1.element.level, $0.offset) < ($0.element.level, $1.offset) }.map(\.element)
        let noReading = failed.count > 1 ? "\(failed.count) readings are missing." : failed.first.map {
            "No reading from \(source(of: $0, hasBattery: readings.power?.hasBattery ?? true))."
        }
        guard let worst = problems.first else {
            if let noReading { return plain("No problems seen.", noReading) }
            return late.isEmpty ? plain("All running well.") : plain("No problems seen.", "Some readings are still on their way.")
        }

        var pieces: [Overview.Piece] = [], more: String?
        let isWell = worst.isAboutSpace && worst.level < .critical && missing.isEmpty && problems.count == 1
        if isWell { pieces.append(.init("All running well.", isLead: true)) }
        let before = (isWell ? " " : "") + worst.before
        if !before.isEmpty { pieces.append(.init(before, isLead: !isWell)) }
        pieces += [.init(worst.subject, isLead: !isWell, isLink: true), .init(worst.rest, isLead: !isWell)]
        if problems.count > 1 {
            more = problems.count == 2 ? "One more thing needs a look." : "\(problems.count - 1) more things need a look."
        } else {
            more = noReading ?? worst.more
        }
        if let more { pieces.append(.init(" " + more)) }
        return Overview(pieces: pieces, category: worst.category, level: worst.level)
    }

    /// Where a reading comes from.
    private static func source(of category: MetricCategory, hasBattery: Bool) -> String {
        switch category {
        case .cpu: return "the CPU"
        case .gpu: return "the GPU"
        case .memory: return "the memory"
        case .thermal: return "the heat sensors"
        case .fan: return "the fans"
        case .network: return "the network"
        case .disk: return "the disk"
        case .power: return hasBattery ? "the battery" : "the power sensor"
        }
    }

    /// Only what deserves attention: warm, busy or half full is normal.
    private static func problems(in category: MetricCategory, _ readings: Readings) -> [Problem] {
        var found: [Problem] = []
        func add(_ level: StatusLevel, before: String = "", _ subject: String, _ rest: String, isAboutSpace: Bool = false) {
            guard level >= .warning else { return }
            found.append(Problem(category: category, level: level, before: before, subject: subject, rest: " \(rest).", isAboutSpace: isAboutSpace))
        }
        switch category {
        case .cpu:
            if let cpu = readings.cpu {
                add(StatusThresholds.cpuPanel(
                    usagePercent: cpu.totalUsage, loadOneMinute: cpu.loadAverage?.oneMinute, coreCount: cpu.perCore.count
                ), "The processor", "is working flat out")
            }
        case .memory:
            if let memory = readings.memory {
                add(StatusThresholds.memory(sample: memory), "Memory",
                    memory.pressure == .critical ? "is very tight" : "is tight")
            }
        case .thermal:
            if let thermal = readings.thermal {
                let heat = StatusThresholds.temperaturePanel(sample: thermal, hasBattery: readings.power?.hasBattery ?? true)
                let part = heat.hotPart.flatMap { $0.source == .peak ? nil : $0.source.displayName }
                add(heat.level, part.map { $0 == "CPU" || $0 == "GPU" ? "The \($0)" : $0 } ?? "Your Mac",
                    heat.level == .critical ? "is very hot" : "is hot")
            }
        case .fan:
            if let fan = readings.fan { add(StatusThresholds.fan(sample: fan), "The fans", "are close to their limit") }
        case .gpu:
            if let usage = readings.gpu?.utilization {
                add(StatusThresholds.gpuPanel(utilizationPercent: usage), "The graphics chip", "is working flat out")
            }
        case .network:
            if readings.network?.connectionHealth?.status == .disconnected {
                add(.critical, "The internet", "is not reachable")
            }
        case .disk:
            for volume in readings.disk?.volumes ?? [] where volume.total > 0 && !volume.isHidden {
                let level = StatusThresholds.disk(usedPercent: Double(volume.used) / Double(volume.total) * 100)
                add(level, before: "Your ", volume.name, level == .critical ? "is almost full" : "is nearly full", isAboutSpace: true)
            }
            if readings.disk?.health?.needsAttention == true { add(.critical, before: "Your ", "drive", "reports a problem") }
        case .power:
            if let power = readings.power, power.hasBattery, power.state == .discharging, let charge = power.charge {
                let level = StatusThresholds.battery(chargePercent: charge, isCharging: false)
                add(level, "The battery", "is down to \(Int(charge.rounded()))%")
            }
        }
        return found
    }

    // MARK: - One app

    /// An app is busier than usual above one and a half times its usual use, and by at least a fifth of a core.
    static let busyFactor = 1.5
    static let busyMinimumPercent = 20.0
    /// Fewer minutes than this do not show what is usual.
    static let usualMinutes = 10

    /// The verdict on an app card.
    /// - Parameter history: What the app used in the last hour.
    public static func app(
        _ app: AppUsage, history: AppHistory.App?, keepsAwake: Bool = false, isTopGraphics: Bool = false, at date: Date
    ) -> String {
        let points = history?.minutePoints(at: date) ?? []
        if let minutes = busyMinutes(points, at: date) {
            return minutes == 1
                ? "Busier than usual for the last minute."
                : "Busier than usual for the last \(minutes) minutes."
        }
        if let growth = MemoryGrowth(points: points, openedAt: app.startDate, at: date) {
            return "Memory is up \(gigabytes(growth.bytes)) \(during(growth.seconds))."
        }
        if keepsAwake { return "Keeps your Mac awake." }
        if isTopGraphics, app.gpuPercent > 0 { return "Uses the graphics chip more than any other app." }
        guard points.count >= usualMinutes else { return "Not watched long enough to compare." }
        return points.count >= 55 ? "About the same as the last hour." : "About the same as the last \(points.count) minutes."
    }

    /// For how many minutes up to now the app has been busier than usual. Nil if it is not, or if nobody can tell.
    public static func busyMinutes(_ points: [AppHistory.Point], at date: Date) -> Int? {
        guard points.count >= usualMinutes, let last = points.last,
              date.timeIntervalSince1970 - last.timestamp <= MemoryGrowth.longestSilence else { return nil }
        // The middle value, because a long burst of work would lift an average.
        let sorted = points.map { Double($0.cpuPercent) }.sorted()
        let usual = sorted[sorted.count / 2]
        let limit = max(usual * busyFactor, usual + busyMinimumPercent)
        var minutes = 0
        var next = last.timestamp
        for point in points.reversed() {
            // A missing minute ends the run.
            guard Double(point.cpuPercent) >= limit, next - point.timestamp <= 90 else { break }
            minutes += 1
            next = point.timestamp
        }
        return minutes > 0 ? minutes : nil
    }

    /// The badge on a memory block, such as "+0.8".
    public static func growthBadge(_ growth: MemoryGrowth) -> String {
        String(format: "+%.1f", growth.bytes / gigabyte)
    }

    /// Such as "Safari grew by 0.8 GB in the last hour."
    public static func growth(of name: String, _ growth: MemoryGrowth) -> String {
        "\(name) grew by \(gigabytes(growth.bytes)) \(during(growth.seconds))."
    }

    /// Below the apps that fill the memory: the largest growth and nothing else.
    /// - Parameters:
    ///   - grown: Every app that has grown.
    ///   - watched: How long the apps have been watched.
    public static func growth(_ grown: [(name: String, growth: MemoryGrowth)], watched: TimeInterval) -> String {
        if let largest = grown.max(by: { $0.growth.bytes < $1.growth.bytes }) {
            let sentence = growth(of: largest.name, largest.growth)
            switch grown.count {
            case 1: return sentence + " The rest held steady."
            case 2: return sentence + " One more app grew."
            default: return sentence + " \(grown.count - 1) more apps grew."
            }
        }
        guard watched >= MemoryGrowth.minimumSeconds else { return "After 20 minutes iStats can tell which apps grow." }
        return "No app grew much \(during(watched))."
    }

    /// Below the line of memory pressure, such as "Normal now. Tight for 4 minutes at 14:05."
    /// - Parameters:
    ///   - tight: When the pressure was above normal, oldest first, from averages of a minute.
    ///   - lasted: How long the last of them was, from `tightSeconds`. Without it, every minute in it counts in full.
    ///   - watched: How far back the readings go.
    ///   - end: The time of the last reading.
    ///   - clock: Writes a time of day.
    public static func pressure(
        _ now: MemoryPressure, tight: [ClosedRange<TimeInterval>], lasted: TimeInterval? = nil, watched: TimeInterval, end: TimeInterval,
        clock: (Date) -> String
    ) -> String {
        func minutes(_ stretch: ClosedRange<TimeInterval>) -> Int {
            // A reading in the middle of a minute stands for all of it.
            max(1, Int(((lasted ?? min(end, stretch.upperBound + 30) - stretch.lowerBound + 30) / 60).rounded()))
        }
        func length(_ minutes: Int) -> String { minutes == 1 ? "a minute" : "\(minutes) minutes" }
        guard now == .normal else {
            let words = now == .critical ? "Very tight now" : "Tight now"
            guard let last = tight.last, minutes(last) > 1 else { return words + "." }
            return "\(words), for \(length(minutes(last)))."
        }
        guard let last = tight.last else {
            return watched < 90 ? "Normal now." : "Normal \(during(watched).replacingOccurrences(of: "in the", with: "for the"))."
        }
        let time = clock(Date(timeIntervalSince1970: last.lowerBound))
        return tight.count == 1
            ? "Normal now. Tight for \(length(minutes(last))) at \(time)."
            : "Normal now. Tight \(tight.count) times, last at \(time)."
    }

    /// How long memory was tight in a stretch. Four minutes rarely begin on the minute: they fill three and a part of two
    /// others, and counting both parts in full would make them five.
    /// - Parameter levels: 0 is normal, averages of a minute and the last reading itself, oldest first.
    public static func tightSeconds(in stretch: ClosedRange<TimeInterval>, levels: [ChartPoint], end: TimeInterval) -> TimeInterval {
        var sum = 0.0, counted: Double?
        // The minutes beside it, which were tight for less than half, belong to it too.
        for level in levels where level.value.isFinite && level.timestamp >= stretch.lowerBound - 90 && level.timestamp <= stretch.upperBound + 90 {
            let minute = (level.timestamp / 60).rounded(.down) * 60
            // The last reading lies in a minute that has its average already.
            guard minute != counted else { continue }
            counted = minute
            sum += min(1, max(0, level.value)) * min(60, max(0, end - minute))
        }
        return sum
    }

    // MARK: - Panels

    /// - Parameters:
    ///   - busiest: The app that uses the most now; 100 is one core.
    ///   - total: What the whole Mac used over the same seconds as `busiest`. The reading of this second can be another.
    public static func cpu(_ sample: CPUSample?, busiest: (name: String, cpuPercent: Double)? = nil, total: Double? = nil) -> String? {
        guard let sample, sample.totalUsage.isFinite else { return nil }
        guard sample.totalUsage >= 10 else { return "Mostly idle." }
        let total = total ?? sample.totalUsage * Double(sample.perCore.count)
        var text: String
        if let busiest, total > 0, busiest.cpuPercent > 0 {
            text = busiest.cpuPercent >= total / 2
                ? "\(busiest.name) does most of the work."
                : "\(busiest.name) is the busiest of several apps."
        } else {
            text = workload(sample.totalUsage) + "."
        }
        if let efficiency = sample.efficiencyUsage, let performance = sample.performanceUsage {
            let small = efficiency * Double(sample.efficiencyCoreCount ?? 0)
            let large = performance * Double(sample.performanceCoreCount ?? 0)
            if small + large > 0 {
                let share = small / (small + large)
                if share >= 0.6 { text += " Efficiency cores carry most of it." }
                if share <= 0.4 { text += " Performance cores carry most of it." }
            }
        }
        return text
    }

    public static func memory(_ sample: MemorySample?) -> String? {
        guard let sample, sample.total > 0 else { return nil }
        // Memory is sold in units of 1024.
        let total = Units.formatBytes(sample.total, standard: .iec, fractionDigits: 0).replacingOccurrences(of: "iB", with: "B")
        let pressure: String
        switch sample.pressure {
        case .normal: pressure = "Pressure is normal."
        case .warning: pressure = "Memory is tight."
        case .critical: pressure = "Memory is very tight."
        }
        return "\(pressure) In use, out of \(total)."
    }

    public static func gpu(_ sample: GPUSample?) -> String? {
        guard let usage = sample?.utilization, usage.isFinite else { return nil }
        let work = usage < 5 ? "Almost idle" : workload(usage)
        guard let watts = sample?.powerWatts, watts.isFinite, watts >= 0 else { return work + "." }
        return String(format: "%@, drawing %.1f W.", work, watts)
    }

    /// What got busy when the heat rose.
    /// - Parameter saysWhen: The short form for one line, with how long ago it was. The chart below it names the part.
    public static func warmedUp(
        _ timeline: HeatTimeline?, part: String = "CPU", unit: Units.TemperatureUnit = .celsius, saysWhen: Bool = false
    ) -> String? {
        guard let timeline else { return nil }
        guard let rise = timeline.rise else {
            let watched = timeline.celsius.count - (timeline.celsius.firstIndex { $0 != nil } ?? 0)
            guard watched >= usualMinutes else { return "Not watched long enough to see what warms it up." }
            return "\(part) heat has not risen much in the last \(watched) minutes."
        }
        if let app = rise.app {
            guard saysWhen else { return "\(part) heat began to rise around the same time as \(app.name) got busy." }
            let ago = timeline.minutes.count - 1 - rise.minute
            return "Heat rose around the same time as \(app.name) got busy, \(ago < 1 ? "just now" : "\(ago) min ago")."
        }
        let degrees = unit == .fahrenheit ? rise.celsius * 1.8 : rise.celsius
        return "\(part) heat rose by \(Int(degrees.rounded()))°. No app was seen getting busy around the same time."
    }

    /// From here on a minute counts as hot.
    public static let hotMinuteCelsius = 70.0

    /// "Loud, after 6 hot" and "minutes of Xcode.": only what was hot while the app was busy, up to now. Nil if that
    /// is less than two minutes. Ask only while the fans are loud.
    /// - Parameter heat: Of the processor or the graphics, without hot spots. The average of each minute, oldest first.
    public static func loudFans(heat: [ChartPoint], app: AppHistory.App?, at date: Date) -> (first: String, second: String)? {
        guard let app, let busy = busyMinutes(app.minutePoints(at: date), at: date) else { return nil }
        var hot = 0, next = date.timeIntervalSince1970
        for minute in heat.reversed() {
            guard minute.value >= hotMinuteCelsius, next - minute.timestamp <= 90 else { break }
            hot += 1
            next = minute.timestamp
        }
        let minutes = min(busy, hot)
        return minutes >= 2 ? ("Loud, after \(minutes) hot", "minutes of \(app.name).") : nil
    }

    /// - Parameter usual: The learned speed at this heat (`FanCurve.speed`).
    public static func fans(_ sample: FanSample?, usual: FanCurve.Speed? = nil) -> String? {
        guard let sample else { return nil }
        guard let fan = sample.fans.max(by: { $0.rpm < $1.rpm }) else { return "This Mac cools itself without fans." }
        guard let zone = FanNoiseZone(rpm: Double(fan.rpm), minRPM: fan.minRPM, maxRPM: fan.maxRPM) else { return nil }
        if fan.rpm == 0 { return sample.fans.count == 1 ? "The fan stands still." : "The fans stand still." }
        let sound = zone == .audible && sample.fans.count == 1 ? "You can hear it" : zone.title
        guard let usual else { return "\(sound). Learning how your fans react." }
        guard !usual.isGuess else { return "\(sound). Not seen often enough at this heat to compare." }
        // A fan follows the heat with a delay, so small differences mean nothing.
        let tolerance = max(300, usual.rpm * 0.15)
        if Double(fan.rpm) > usual.rpm + tolerance { return "\(sound), and faster than usual at this heat." }
        if Double(fan.rpm) < usual.rpm - tolerance { return "\(sound), and slower than usual at this heat." }
        return "\(sound), and normal at this heat."
    }

    public static func network(_ health: NetworkConnectionHealth?, _ fitness: ConnectionFitness) -> String? {
        guard let health else { return nil }
        if health.status == .disconnected { return "The internet is not reachable." }
        if health.isProbing { return "Checking the connection." }
        switch (fitness.videoCalls, fitness.onlineGames) {
        case (.good, .good): return "Good enough for video calls and online games."
        case (.good, _): return "Good enough for video calls."
        case (.notGood(let problem), _): return "Not good enough for video calls: \(words(for: problem))."
        case (.unknown, _), (.notSeenYet, _): return "Connected. How good it is has not been measured."
        }
    }

    /// The small line under "Video calls", "Online games" or "4K video".
    public static func fitness(_ verdict: ConnectionFitness.Verdict) -> String {
        switch verdict {
        case .good: return "Good enough"
        case .notGood(let problem): return words(for: problem)
        case .notSeenYet: return "Not seen yet"
        case .unknown: return "Not measured"
        }
    }

    public static func disk(_ volume: VolumeCapacity?, health: DiskHealth? = nil) -> String? {
        guard let volume, volume.total > 0 else { return nil }
        let share = Int((Double(volume.used) / Double(volume.total) * 100).rounded())
        let used = "\(share)% of \(Units.formatBytes(volume.total, standard: .si, fractionDigits: 0)) is used."
        guard let health else { return used }
        return (health.needsAttention ? "The drive reports a problem. " : "Drive health is good. ") + used
    }

    /// - Parameters:
    ///   - without: Names of the apps already taken out of the forecast.
    ///   - clock: How the interface writes a time.
    public static func battery(_ forecast: BatteryForecast?, without: [String] = [], clock: (Date) -> String) -> String? {
        guard let forecast else { return nil }
        let end = clock(forecast.emptyDate)
        guard !without.isEmpty else { return "The battery lasts until about \(end)." }
        return "Without \(list(without)), it lasts until about \(end)."
    }

    /// Such as "+2 h 9 m". Nil if it is not worth quitting an app for, below 5 minutes.
    public static func timeGained(_ seconds: TimeInterval?) -> String? {
        guard let seconds, seconds >= 5 * 60 else { return nil }
        return duration(seconds).map { "+" + $0 }
    }

    /// Such as "4 h 58 m".
    public static func duration(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= 0, seconds < 1e9 else { return nil }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) m" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) m"
    }

    public static func alert(_ replay: AlertReplay?) -> String? {
        guard let replay else { return nil }
        guard replay.hasEnoughReadings else { return "Not enough readings yet to try this limit." }
        let about = replay.isGuess ? "about " : ""
        // Readings do not always go back a whole hour.
        let time = during(replay.measuredSeconds)
        switch replay.firings.count {
        case 0: return "Would have stayed quiet \(time)."
        case 1: return "Would have told you \(about)once \(time)."
        default: return "Would have told you \(about)\(replay.firings.count) times \(time)."
        }
    }

    // MARK: - Words

    private static func workload(_ percent: Double) -> String {
        percent < 40 ? "Light work" : (percent < 80 ? "Busy" : "Working hard")
    }

    private static func words(for problem: ConnectionFitness.Problem) -> String {
        switch problem {
        case .offline: return "offline"
        case .delay(let ms): return "\(Int(ms.rounded())) ms delay"
        case .loss(let percent): return percent < 1 ? "under 1% lost" : "\(Int(percent.rounded()))% lost"
        case .unevenDelay(let ms): return "delay varies by \(Int(ms.rounded())) ms"
        }
    }

    /// "GPU is turned off" for "GPU Is Turned Off". Names such as GPU, SoC and the letter of a core stay as they are.
    public static func sentenceCased(_ title: String) -> String {
        title.split(separator: " ", omittingEmptySubsequences: false).enumerated().map { index, word in
            let letters = word.filter(\.isLetter)
            guard index > 0, letters.count > 1, letters.dropFirst().allSatisfy(\.isLowercase) else { return String(word) }
            return word.lowercased()
        }.joined(separator: " ")
    }

    /// Memory is counted in units of 1024, like the numbers beside these sentences.
    private static let gigabyte = 1_073_741_824.0
    private static func gigabytes(_ bytes: Double) -> String { String(format: "%.1f GB", bytes / gigabyte) }

    /// "In the last hour" only if it was close to an hour.
    static func during(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes >= 55 ? "in the last hour" : "in the last \(minutes) minutes"
    }

    private static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}
