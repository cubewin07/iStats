import SwiftUI
import iStatsCore

/// Everything the Overview picture shows. Each part has its own reading, because they arrive at different moments and
/// can be missing or turned off one by one.
struct OverviewReading: Equatable {
    enum Part<Value: Equatable>: Equatable {
        /// Before its first reading.
        case waiting
        case reading(Value)
        /// macOS does not report it. Never shown as 0.
        case missing
        /// Turned off in Settings.
        case off

        var value: Value? {
            if case .reading(let value) = self { return value }
            return nil
        }
    }

    struct Load: Equatable {
        let percent: Double
        /// In percent, from `MinuteCurve.points`.
        let minute: [MinuteCurve.Point]
        /// The app that uses the most.
        var app: String?
        var watts: Double?
    }

    struct Memory: Equatable {
        let used: UInt64
        let total: UInt64
    }

    /// The drive of macOS.
    struct Disk: Equatable {
        let freeBytes: UInt64
        /// 0 to 1.
        let usedShare: Double
    }

    struct Heat: Equatable {
        let celsius: Double
        /// The hottest part, such as "CPU".
        let part: String
    }

    struct Traffic: Equatable {
        /// "Wi-Fi", "Ethernet".
        let kind: String
        /// Only shown and never stored.
        var name: String?
        /// Bytes per second.
        let down: Double
        let up: Double
        /// Downloads in bytes per second, from `MinuteCurve.points`.
        let minute: [MinuteCurve.Point]
    }

    struct Fan: Equatable {
        let rpm: Int
        /// Between its slowest and its fastest speed, 0 to 1. Nil if the Mac does not say.
        let share: Double?
    }

    enum Power: Equatable {
        case battery(BatteryReading)
        /// A Mac without a battery: what all of it uses, and its lowest and highest use of the day.
        case watts(PowerShares, day: DayRange?)
    }

    var cpu = Part<Load>.waiting
    var gpu = Part<Load>.waiting
    var memory = Part<Memory>.waiting
    var disk = Part<Disk>.waiting
    var thermal = Part<Heat>.waiting
    var network = Part<Traffic>.waiting
    /// In the order of the places, at most as many as the picture has (`MachineLayout.drawnFans`).
    var fans = Part<[Fan]>.waiting
    var power = Part<Power>.waiting
    /// Categories with an alert going on.
    var alerts: Set<MetricCategory> = []

    var temperatureUnit = Units.TemperatureUnit.celsius
    var networkUnit = Units.NetworkUnit.bytesPerSecond
    var byteStandard = Units.ByteUnitStandard.si

    var off: Set<MetricCategory> {
        var off: Set<MetricCategory> = []
        if cpu == .off { off.insert(.cpu) }
        if gpu == .off { off.insert(.gpu) }
        if memory == .off { off.insert(.memory) }
        if disk == .off { off.insert(.disk) }
        if thermal == .off { off.insert(.thermal) }
        if network == .off { off.insert(.network) }
        if fans == .off { off.insert(.fan) }
        if power == .off { off.insert(.power) }
        return off
    }

    /// Without any reading, but still with what is turned off.
    func emptied(_ isMissing: Bool) -> OverviewReading {
        func empty<Value>(_ part: Part<Value>) -> Part<Value> { part == .off ? .off : isMissing ? .missing : .waiting }
        var reading = self
        reading.cpu = empty(cpu)
        reading.gpu = empty(gpu)
        reading.memory = empty(memory)
        reading.disk = empty(disk)
        reading.thermal = empty(thermal)
        reading.network = empty(network)
        reading.fans = empty(fans)
        reading.power = empty(power)
        reading.alerts = []
        return reading
    }
}

/// Words, places and drawings for one reading. The picture and the gallery both use it.
struct OverviewContent {
    struct Text: Equatable {
        /// Unique on its part.
        let name: String
        let text: String
        let style: Cutaway.Typography.Style
        let rect: CGRect
        let alignment: Alignment

        /// The part of the line that its letters take.
        var written: CGRect {
            let width = min(rect.width, style.width(of: text).rounded(.up) + 1)
            let x = alignment == .trailing ? rect.maxX - width : alignment == .center ? rect.midX - width / 2 : rect.minX
            return CGRect(x: x, y: rect.minY, width: width, height: rect.height)
        }
    }

    struct Item: Equatable, Identifiable {
        let id: String
        let category: MetricCategory
        let pane: OverviewPlaces.Pane
        let live: OverviewLive
        let texts: [Text]
        let spoken: String
        /// Of the words, in light and dark.
        let inks: [iStatsCore.RGBColor]
    }

    let art: OverviewArt
    /// In the order of the bottom bar. VoiceOver reads them like this.
    let items: [Item]

    init(reading: OverviewReading?, places: OverviewPlaces, moment: PictureStage.Moment, clock: (Date) -> String) {
        var reading = reading ?? OverviewReading()
        switch moment {
        case .live, .paused: break
        case .first: reading = reading.emptied(false)
        case .missing: reading = reading.emptied(true)
        }
        let isPaused = moment == .paused
        art = OverviewArt(places: places, off: reading.off, isPaused: isPaused)

        func item(_ category: MetricCategory, _ id: String, _ pane: OverviewPlaces.Pane, _ words: Words) -> Item {
            let isOff = reading.off.contains(category), hasLamp = reading.alerts.contains(category) && !isOff
            let inks = [false, true].map { dark -> iStatsCore.RGBColor in
                let color = CutawayPalette.OpenedPart(category, dark: dark).text
                return isPaused ? color.saturated(by: CutawayPalette.pausedCardSaturation) : color
            }
            return Item(
                id: id, category: category, pane: pane,
                live: OverviewLive(category: category, pane: pane, drawing: words.drawing, hasLamp: hasLamp, isPaused: isPaused, isFront: places.map.stand != nil, isLow: places.isLow),
                texts: words.texts, spoken: words.spoken + (hasLamp ? ", needs attention" : ""), inks: inks)
        }

        var items: [Item] = []
        for category in PanelDestination.strip(categories: MetricCategory.allCases).compactMap(\.category) {
            if category == .fan {
                let fans = places.fans, values = reading.fans.value
                for (index, fan) in fans.enumerated() {
                    let shown = values.map { index < $0.count ? OverviewReading.Part.reading($0[index]) : .missing } ?? reading.fans.emptyFan
                    let pane = OverviewPlaces.Pane(rect: fan.frame, radius: fan.radius)
                    items.append(item(.fan, "fan\(index)", pane, .fan(shown, fan, name: fans.count == 1 ? "Fan" : "Fan \(index + 1)")))
                }
            } else if let pane = places.pane(category) {
                let words: Words, lamp: CGFloat = reading.alerts.contains(category) ? 14 : 0
                switch category {
                case .cpu: words = .load("CPU", reading.cpu, pane.rect, isGPU: false, lamp: lamp)
                case .gpu: words = .load("GPU", reading.gpu, pane.rect, isGPU: true, lamp: lamp)
                case .memory: words = .memory(reading.memory, pane.rect)
                case .disk: words = .disk(reading.disk, pane.rect, lamp: lamp)
                case .thermal: words = .heat(reading.thermal, places, reading.temperatureUnit, lamp: lamp)
                case .network: words = .network(reading.network, pane.rect, reading.networkUnit, reading.byteStandard, lamp: lamp)
                default: words = .power(reading.power, pane, places, lamp: lamp, clock)
                }
                items.append(item(category, category.rawValue, pane, words))
            }
        }
        self.items = items
    }
}

private extension OverviewReading.Part {
    /// The same state for one of several fans.
    var emptyFan: OverviewReading.Part<OverviewReading.Fan> {
        switch self {
        case .off: return .off
        case .waiting: return .waiting
        case .reading, .missing: return .missing
        }
    }
}

// MARK: - Words

private struct Words {
    typealias Style = Cutaway.Typography
    typealias Text = OverviewContent.Text

    let pane: CGRect
    var texts: [Text] = []
    var drawing = OverviewLive.Drawing.nothing
    var spoken = ""

    init(_ pane: CGRect) { self.pane = pane }

    /// The letters of the system font stand this much of their size below the middle of their line.
    private static let baseline: CGFloat = 0.378

    /// Text in a line of its own, counted from the upper left corner of the part.
    mutating func add(
        _ name: String, _ text: String, _ style: Style.Style, x: CGFloat = 11, y: CGFloat, height: CGFloat, right: CGFloat = 11, _ alignment: Alignment = .leading
    ) {
        texts.append(Text(
            name: name, text: text, style: style,
            rect: CGRect(x: pane.minX + x, y: pane.minY + y, width: max(0, pane.width - x - right), height: height), alignment: alignment))
    }

    /// Text on a common baseline, `y` below the upper edge of the part.
    mutating func add(
        _ name: String, _ text: String, _ style: Style.Style, x: CGFloat = 11, baseline y: CGFloat, right: CGFloat = 11, _ alignment: Alignment = .leading
    ) {
        let height = style.size * 1.1
        add(name, text, style, x: x, y: y - style.size * Self.baseline - height / 2, height: height, right: right, alignment)
    }

    /// The name of the part, with a note on the right if there is room.
    mutating func title(_ name: String, note: String? = nil, y: CGFloat = 9, height: CGFloat = 15, right: CGFloat = 11) {
        let end = Style.partName.width(of: name) + 6
        add("name", name, Style.partName, y: y, height: height, right: right)
        // Three letters and dots say nothing.
        guard let note, pane.width - 11 - right - end >= min(26, Style.openedNote.width(of: note)) else { return }
        add("note", note, Style.openedNote, x: 11 + end, y: y + 0.4, height: height, right: right, .trailing)
    }

    /// The name of an app if it fits whole, or its last word: "Chrome" for "Google Chrome". Three letters and dots name nothing.
    func appName(_ name: String?, beside title: String, right: CGFloat) -> String? {
        let room = pane.width - 11 - right - Style.partName.width(of: title) - 6
        return [name, name?.split(separator: " ").last.map(String.init)].compactMap { $0 }
            .first { $0.count > 1 && Style.openedNote.width(of: $0) <= room }
    }

    /// The largest size up to `size` at which a number fits.
    func number(_ text: String, _ size: CGFloat, right: CGFloat = 5) -> Style.Style {
        let styles = Style.openedNumbers.filter { $0.size <= size }
        return styles.first { $0.width(of: text) <= pane.width - 11 - right } ?? styles[styles.count - 1]
    }

    /// Only the name, or the name and that there is no reading. True if that was all.
    mutating func isEmpty<Value>(_ part: OverviewReading.Part<Value>, _ name: String, spokenName: String? = nil) -> Bool {
        let spokenName = spokenName ?? name, isShort = pane.height < 72, top: CGFloat = isShort ? max(3, min(9, (pane.height - 28) / 2)) : 9
        switch part {
        case .reading: return false
        case .waiting:
            title(name, y: top)
            spoken = "\(spokenName), waiting for the first reading"
        case .off:
            title(name, y: top)
            spoken = "\(spokenName), turned off"
        case .missing:
            title(name, y: top)
            if isShort {
                let text = Style.openedNote.width(of: "No reading") <= pane.width - 14 ? "No reading" : "—"
                add("no reading", text, Style.openedNote, y: pane.height - top - 14, height: 14, right: 3)
            } else {
                // Two lines in a narrow part.
                let isNarrow = Style.openedNote.width(of: "No reading") > pane.width - 16
                let lines = isNarrow ? ["No", "reading"] : ["No reading"], height = 13 * CGFloat(lines.count)
                // Between the name and the lines below, which leave little room in a narrow and low part.
                let y = pane.height - 33.2 - height
                if y >= top + 12 { add("number", "—", number("—", 22), y: y, height: 24.2) }
                for (index, line) in lines.enumerated() {
                    add(line, line, Style.openedNote, y: pane.height - 9 - height + 13 * CGFloat(index), height: 13, right: 5)
                }
            }
            spoken = "\(spokenName), no reading"
        }
        return true
    }

    static func whole(_ value: Double) -> String { ChipReading.whole(value) }

    // MARK: CPU and GPU

    static func load(_ name: String, _ part: OverviewReading.Part<OverviewReading.Load>, _ pane: CGRect, isGPU: Bool, lamp: CGFloat) -> Words {
        var words = Words(pane)
        if words.isEmpty(part, name) { return words }
        guard let load = part.value else { return words }
        let percent = whole(load.percent) + "%", watts = load.watts.map(BatteryReading.watts)
        let isNarrow = pane.width < 80, isShort = pane.height < 72, isWide = pane.width > 90
        let top: CGFloat = isShort ? 5 : 9
        // The GPU says its watts below the number. Only a wide one has room for the app as well.
        let app = isGPU ? (isWide ? load.app : nil) : isNarrow ? nil : load.app
        words.title(name, note: words.appName(app, beside: name, right: 11 + lamp), y: top, height: isShort ? 14 : 15, right: 11 + lamp)
        if isShort {
            words.add("number", percent, words.number(percent, pane.height < 48 ? 19 : 25), y: top + 14, height: pane.height - top - 14 - 3, right: 5)
        } else if isGPU {
            let style = words.number(percent, isWide ? 28 : 21)
            words.add("number", percent, style, y: 26, height: isWide ? 30.8 : 23.1, right: 5)
            if let watts { words.add("watts", watts, Style.openedNote, y: isWide ? 57 : 50, height: 14) }
        } else {
            let size: CGFloat = pane.height > 120 ? 34 : isNarrow ? 25 : 28
            words.add("number", percent, words.number(percent, size), y: 25, height: size * 1.1, right: 5)
            if isNarrow, let app = load.app { words.add("app", app, Style.openedNote, y: 53, height: 14, right: 5) }
        }
        // On a low screen it ends below the name.
        let height = isShort ? pane.height - top - 14 : (pane.height * (isGPU && isWide ? 0.34 : 0.72)).rounded()
        let small = words.texts.filter { $0.style.size < 19 }.map(\.rect.maxY).max() ?? .infinity
        words.drawing = load.minute.count > 1 ? .wave(load.minute.map { .init(x: $0.x, y: $0.value / 100) }, height: height, clear: small) : .nothing
        words.spoken = ["\(name), \(whole(load.percent)) percent", load.app.map { "mostly \($0)" }, isGPU ? watts : nil].compactMap { $0 }.joined(separator: ", ")
        return words
    }

    // MARK: Memory and Disk

    private mutating func amount(_ name: String, _ number: String, _ note: String, unit: String, right: CGFloat = 11) {
        if pane.height < 72 {
            let isLow = pane.height < 40
            title(name, y: isLow ? 3 : 5, height: 14, right: right)
            // Without room for the second line, the unit stands beside the number.
            let style = self.number(number, isLow ? 17 : pane.height < 52 ? 19 : 22, right: 28), y: CGFloat = isLow ? 17 : 19
            let height = pane.height - y - (isLow ? 2 : 4)
            add("number", number, style, y: y, height: height, right: 5)
            let end = 11 + style.width(of: number) + 3
            add("unit", unit, Style.openedNote, x: end, baseline: y + height / 2 + style.size * Self.baseline, right: 4)
        } else {
            title(name, right: right)
            add("number", number, self.number(number, 22), y: pane.height - 47.2, height: 24.2, right: 5)
            add("unit", note, Style.openedNote, y: pane.height - 23, height: 14, right: 4)
        }
    }

    static func memory(_ part: OverviewReading.Part<OverviewReading.Memory>, _ pane: CGRect) -> Words {
        var words = Words(pane)
        if words.isEmpty(part, "Memory") { return words }
        guard let memory = part.value else { return words }
        let used = MemoryReading.parts(memory.used), total = MemoryReading.parts(memory.total, digits: 0)
        let all = "\(total.number) \(total.unit)"
        let number = used.unit == total.unit ? used.number : "\(used.number) \(used.unit)"
        words.amount("Memory", number, "of \(all)", unit: total.unit)
        words.drawing = .level(memory.total > 0 ? Double(memory.used) / Double(memory.total) : 0)
        words.spoken = "Memory, \(used.number) \(used.unit) of \(all) used"
        return words
    }

    static func disk(_ part: OverviewReading.Part<OverviewReading.Disk>, _ pane: CGRect, lamp: CGFloat) -> Words {
        var words = Words(pane)
        if words.isEmpty(part, "Disk") { return words }
        guard let disk = part.value else { return words }
        let size = DriveReading.size(disk.freeBytes).split(separator: " ").map(String.init)
        let free = (number: size.first ?? "—", unit: size.count > 1 ? size[1] : "")
        words.amount("Disk", free.number, "\(free.unit) free", unit: free.unit, right: 11 + lamp)
        words.drawing = .level(disk.usedShare)
        words.spoken = "Disk, \(free.number) \(free.unit) free"
        return words
    }

    // MARK: Heat

    static func heat(_ part: OverviewReading.Part<OverviewReading.Heat>, _ places: OverviewPlaces, _ unit: Units.TemperatureUnit, lamp: CGFloat) -> Words {
        var words = Words(places.pane(.thermal)?.rect ?? .zero)
        let height = words.pane.height, isShort = height < 37
        // A part that is off has no scale, so its name is that of the category.
        if part == .off {
            words.add("name", "Heat", Style.partName, y: places.heatShape == .line ? (height - 15) / 2 : 9, height: 15)
            words.spoken = "Temperature, turned off"
            return words
        }
        let heat = part.value, degrees = heat.map { TemperatureReading.degrees($0.celsius, unit) } ?? (part == .missing ? "—" : nil)
        let name = heat.map { "Hottest, \($0.part)" } ?? "Hottest"
        switch places.heatShape {
        case .line:
            let line: CGFloat = isShort ? 14.5 : degrees == nil ? 18 : 20.2
            words.add("name", name, Style.partName, baseline: line, right: 46 + lamp)
            if let degrees { words.add("number", degrees, Style.openedSpeed, baseline: line, right: 11 + lamp, .trailing) }
        case .narrow:
            let isLow = height < 60
            words.title("Hottest", note: heat?.part, y: isLow ? 4 : 9, height: isLow ? 14 : 15, right: 11 + lamp)
            if let degrees {
                let size: CGFloat = isLow ? 19 : 26, top = isLow ? 18 : 24 + (places.heatScale.minY - words.pane.minY - 24 - 28.6) / 2
                words.add("number", degrees, words.number(degrees, size), y: top, height: isLow ? places.heatScale.minY - words.pane.minY - 19 : 28.6, right: 5)
            }
        case .wide:
            words.add("name", name, Style.partName, baseline: 25.4, right: 50 + lamp)
            if let degrees { words.add("number", degrees, Style.openedDegrees, baseline: 25.4, right: 11 + lamp, .trailing) }
        }
        if let heat { words.drawing = .hottest(places.heatMarker(celsius: heat.celsius)) }
        words.spoken = heat.map { "Temperature, hottest is \($0.part), \(TemperatureReading.spoken($0.celsius, unit))" }
            ?? (part == .missing ? "Temperature, no reading" : "Temperature, waiting for the first reading")
        return words
    }

    // MARK: Network

    /// Both speeds in the unit of the faster one, so that it is written once.
    static func speeds(_ traffic: OverviewReading.Traffic, _ unit: Units.NetworkUnit, _ standard: Units.ByteUnitStandard) -> (down: String, up: String, unit: String) {
        let most = max(traffic.down, traffic.up), parts = Units.rateComponents(most, unit: unit, standard: standard)
        let isLarge = ["M", "G", "T"].contains { parts.unit.hasPrefix($0) }
        func text(_ speed: Double) -> String {
            let value = most > 0 ? speed / most * parts.value : 0
            return String(format: isLarge && value < 99.95 ? "%.1f" : "%.0f", value)
        }
        return (text(traffic.down), text(traffic.up), parts.unit)
    }

    static func network(
        _ part: OverviewReading.Part<OverviewReading.Traffic>, _ pane: CGRect, _ unit: Units.NetworkUnit, _ standard: Units.ByteUnitStandard, lamp: CGFloat
    ) -> Words {
        var words = Words(pane)
        if words.isEmpty(part, "Network") { return words }
        guard let traffic = part.value else { return words }
        let speeds = speeds(traffic, unit, standard), isNarrow = pane.width < 120
        let isShort = pane.height < (isNarrow ? 66 : 50)
        let style = isShort ? Style.openedSpeedLow : isNarrow ? Style.openedSpeedNarrow : Style.openedSpeed
        let line: CGFloat = isShort ? 14 : isNarrow ? 17 : 18, bottom: CGFloat = isShort ? 4 : 10.5
        let last = pane.height - bottom - line
        if isNarrow {
            words.title(traffic.kind, y: isShort ? 3 : 9, height: isShort ? 14 : 15, right: 11 + lamp)
            words.add("down", "↓ \(speeds.down)", style, y: last - line, height: line)
            let up = "↑ \(speeds.up)"
            words.add("up", up, style, y: last, height: line)
            words.add("unit", speeds.unit, Style.smallest, x: 11 + style.width(of: up + " "), baseline: last + line / 2 + style.size * baseline, right: 3)
        } else {
            words.title("Network", note: traffic.name ?? traffic.kind, y: isShort ? 3 : 9, height: isShort ? 14 : 15, right: 11 + lamp)
            let both = "↓ \(speeds.down)  ↑ \(speeds.up)"
            words.add("speeds", both, style, y: last, height: line)
            words.add("unit", speeds.unit, Style.smallest, x: 11 + style.width(of: both + " "), baseline: last + line / 2 + style.size * baseline, right: 5)
        }
        // An idle connection must not look busy.
        let most = max(100_000, (traffic.minute.map(\.value).max() ?? 0) * (isNarrow ? 1.09 : 1.304))
        if traffic.minute.count > 1 {
            words.drawing = .wave(traffic.minute.map { .init(x: $0.x, y: $0.value / most) }, height: isShort ? 5 : isNarrow ? (pane.height < 74 ? 8 : 12) : pane.height < 58 ? 13 : 18)
        }
        words.spoken = "Network, \(traffic.name ?? traffic.kind), \(speeds.down) \(speeds.unit) down, \(speeds.up) \(speeds.unit) up"
        return words
    }

    // MARK: Fans

    static func fan(_ part: OverviewReading.Part<OverviewReading.Fan>, _ place: OverviewPlaces.Fan, name: String) -> Words {
        var words = Words(place.frame)
        let middle = place.radius, inset = middle - max(17, place.discRadius)
        switch part {
        case .off: words.spoken = "\(name), turned off"
        case .waiting: words.spoken = "\(name), waiting for the first reading"
        case .missing:
            words.add("number", "—", Style.openedFan, x: inset, y: middle - 7, height: 14, right: inset, .center)
            words.spoken = "\(name), no reading"
        case .reading(let fan):
            let number = Units.groupedCount(fan.rpm)
            if place.discRadius > 16 {
                words.add("number", number, Style.openedFan, x: inset, y: middle - 13, height: 14, right: inset, .center)
                words.add("unit", "RPM", Style.openedFanUnit, x: inset, y: middle + 1, height: 12, right: inset, .center)
            } else {
                words.add("number", number, Style.openedFanLow, x: inset, y: middle - 7, height: 14, right: inset, .center)
            }
            words.drawing = .speed(share: fan.share ?? 0)
            words.spoken = "\(name), \(number) RPM" + (fan.share.map { ", \(whole($0 * 100)) percent of its range" } ?? "")
        }
        return words
    }

    // MARK: Battery and Power

    static func power(
        _ part: OverviewReading.Part<OverviewReading.Power>, _ pane: OverviewPlaces.Pane, _ places: OverviewPlaces, lamp: CGFloat, _ clock: (Date) -> String
    ) -> Words {
        var words = Words(pane.rect)
        let name = places.hasBattery ? "Battery" : "Power", isShort = pane.rect.height < 80
        let x: CGFloat = places.hasBattery ? 17 : isShort ? 20 : pane.rect.height > 110 ? 26 : 24
        switch part {
        case .reading(.battery(let battery)): words.battery(battery, lamp, clock)
        case .reading(.watts(let shares, let day)): words.watts(shares, day, x: x, lamp: lamp, radius: pane.radius, isFront: places.map.stand != nil, clock)
        case .waiting, .off, .missing:
            words.add("name", name, Style.partName, x: x, y: isShort ? 7 : 13, height: 15, right: x)
            words.spoken = "\(name), " + (part == .off ? "turned off" : part == .missing ? "no reading" : "waiting for the first reading")
            guard part == .missing else { break }
            let style = isShort ? Style.openedNumbers[4] : Style.openedCharge
            words.add("number", "—", style, x: x, y: words.pane.height - style.size - (isShort ? 5 : 13), height: style.size, right: x)
            words.add("no reading", "No reading", Style.small, x: x + 90, y: isShort ? 7 : 13, height: 15, right: x, .trailing)
        }
        return words
    }

    private mutating func battery(_ battery: BatteryReading, _ lamp: CGFloat, _ clock: (Date) -> String) {
        let isShort = pane.height < 100, right = 17 + lamp
        let time: (strong: String, quiet: String)?
        switch battery.ahead {
        case .empties(let end):
            time = PanelSentences.duration(end.timeIntervalSince(battery.now)).map { ("\($0) left", "until about \(clock(end))") }
        case .fills(let end):
            time = PanelSentences.duration(end.timeIntervalSince(battery.now)).map { ("\($0) until full", "at about \(clock(end))") }
        case .stays, .unknown: time = battery.timeLeft(clock: clock)
        }
        let watts = battery.macWatts.map(BatteryReading.watts)
        let title = ["Battery", watts.map { "using \($0)" }].compactMap { $0 }.joined(separator: ", ")
        let percent = battery.charge.map { Self.whole($0) + "%" } ?? "—"
        let strong = isShort ? Style.bodyStrong : Style.chargeTime, room = time.map { strong.width(of: $0.strong) + 1 } ?? 0
        if isShort {
            // One line, like the watts of a Mac without a battery. The curve lies below it.
            let style = Style.openedNumbers[4], line: CGFloat = 23, x = 17 + style.width(of: percent) + 8
            add("number", percent, style, x: 17, baseline: line)
            let isTight = x + Style.partName.width(of: title) + 8 + room + right > pane.width
            add("name", isTight ? "Battery" : title, Style.partName, x: x, baseline: line, right: right + room)
            if let time { add("time", time.strong, strong, x: pane.width - right - room, baseline: line, right: right, .trailing) }
        } else {
            add("name", title, Style.partName, x: 17, y: 13, height: 15, right: right + room)
            if let time {
                add("time", time.strong, strong, x: pane.width - right - room, y: 11, height: 20, right: right, .trailing)
                add("until", time.quiet, Style.small, x: pane.width / 2, y: 31, height: 16, right: 17, .trailing)
            }
            add("number", percent, Style.openedCharge, x: 17, y: pane.height - 47, height: 34)
        }
        if let charge = battery.charge { drawing = .charge(battery.curve, now: battery.now, percent: charge, battery.ahead) }
        spoken = ["Battery", battery.charge.map { "\(Self.whole($0)) percent" } ?? "charge not known", watts.map { "using \($0)" }, time.map { "\($0.strong), \($0.quiet)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private mutating func watts(_ shares: PowerShares, _ day: DayRange?, x: CGFloat, lamp: CGFloat, radius: CGFloat, isFront: Bool, _ clock: (Date) -> String) {
        let isTall = pane.height > 110, isShort = pane.height < 80
        let style = isTall ? Style.openedCharge : isShort ? Style.openedWattsLow : Style.openedWatts
        let top: CGFloat = isTall ? 14 : isShort ? 4 : 9, line = top + style.size * (0.5 + Self.baseline)
        let total = BatteryReading.watts(shares.totalWatts), end = x + style.width(of: total) + 10
        add("number", total, style, x: x, y: top, height: style.size)
        add("name", "Power", Style.partName, x: end, baseline: line)
        if let day {
            func round(_ watts: Double) -> String { String(Int(watts.rounded())) }
            let range = "\(round(day.range.lowerBound)) to \(round(day.range.upperBound)) W", right = max(x, 11 + lamp)
            let text = "\(range) \(day.words(clock: clock))", name = end + Style.partName.width(of: "Power") + 6
            // Without room for the time, the range would claim to be that of the whole day.
            if Style.smallNumber.width(of: text) <= pane.width - name - right {
                add("today", text, Style.smallNumber, x: name, baseline: line, right: right, .trailing)
            } else if isTall {
                // The time gets a line of its own beside the large number.
                add("range", range, Style.smallNumber, x: name, baseline: line - 15, right: right, .trailing)
                add("today", day.words(clock: clock), Style.smallNumber, x: name, baseline: line, right: right, .trailing)
            }
        }

        let parts = [(PowerShares.Segment.Kind.cpu, "CPU", shares.cpuWatts), (.gpu, "GPU", shares.gpuWatts), (.rest, isFront ? "Screen and the rest" : "The rest", shares.restWatts)]
            .compactMap { kind, name, watts in watts.map { (kind: kind, name: name, watts: $0, text: BatteryReading.watts($0)) } }
        let height: CGFloat = isTall ? 52 : isShort ? min(30, pane.height - 27) : 40, bottom: CGFloat = isTall ? 14 : isShort ? 4 : 10
        // On a low screen the ends of the part are round, and the bars stay inside.
        let round = max(0, radius - bottom), inset = isShort ? max(x - 12, (radius - (radius * radius - round * round).squareRoot()).rounded(.up) + 1) : x - 12
        func padding(_ index: Int) -> CGFloat { index == 0 && !isShort ? 16 : 9 }
        let least = parts.enumerated().map { index, part -> CGFloat in
            let number = Style.coreNumberSmall.width(of: part.text)
            // In one line with its name.
            let words = isShort ? Style.openedNote.width(of: part.kind == .rest ? "The rest" : part.name) + 4 + Style.smallStrong.width(of: part.text) : number
            return max(isTall ? 66 : 62, words + padding(index) + 7)
        }
        let widths = OverviewWatts.widths(parts.map(\.watts), least: least, padding: parts.indices.map { 2 * padding($0) }, room: pane.width - 2 * inset - 3 * CGFloat(parts.count - 1))
        var left = inset, bars: [OverviewWatts.Bar] = []
        for (index, part) in parts.enumerated() {
            let bar = CGRect(x: pane.minX + left, y: pane.maxY - bottom - height, width: widths[index], height: height)
            bars.append(.init(kind: part.kind, rect: bar, watts: part.watts))
            let at = left + padding(index), room = pane.width - left - widths[index] + 4
            let name = Style.openedNote.width(of: part.name) <= widths[index] - padding(index) - (isShort ? 60 : 4) ? part.name : part.kind == .rest ? "The rest" : part.name
            if isShort {
                add("\(name) name", name, Style.openedNote, x: at, y: bar.minY - pane.minY, height: height, right: room)
                add("\(name) watts", part.text, Style.smallStrong, x: at + Style.openedNote.width(of: name) + 4, y: bar.minY - pane.minY, height: height, right: room)
            } else {
                let y = bar.midY - pane.minY - 15.5
                add("\(name) name", name, Style.openedNote, x: at, y: y, height: 14, right: room)
                add("\(name) watts", part.text, Style.coreNumberSmall, x: at, y: y + 14, height: 17, right: room)
            }
            left += widths[index] + 3
        }
        drawing = .watts(bars)
        let range = day.map { ["\(Int($0.range.lowerBound.rounded())) to \(Int($0.range.upperBound.rounded())) W \($0.words(clock: clock))"] } ?? []
        spoken = (["Power, \(total)"] + range + parts.map { "\($0.name) \($0.text)" }).joined(separator: ", ")
    }
}
