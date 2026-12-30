import SwiftUI
import iStatsCore

/// The Battery picture: charger, Mac and battery with the power between them, and today's charge with its forecast.
/// Measures are those of the boards `A-Battery`, `-Charging`, `-Plugged` and `-Weak`.
struct BatteryArt: PictureArt {
    static let destination = PanelDestination.category(.power)
    static let charger = CGRect(x: 14, y: 122, width: 164, height: 78)
    static let mac = CGRect(x: 242, y: 122, width: 164, height: 78)
    static let shell = CGRect(x: 14, y: 230, width: 384, height: 128)
    static let pole = CGRect(x: 400, y: 278, width: 6, height: 32)
    /// The charge, inside the shell.
    static let plot = CGRect(x: 21, y: 237, width: 370, height: 114)
    static let plotRadius: CGFloat = 23

    let id = "battery"

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        for node in [Self.charger, Self.mac] { painter.card(node, radius: 26, of: Self.destination) }
        painter.card(Self.shell, radius: 30, of: Self.destination)
        let skin = CutawayPalette.Skin(for: Self.destination, dark: painter.isDark)
        let pole = Painter.rounded(Self.pole, topLeft: 1, topRight: 5, bottomRight: 5, bottomLeft: 1)
        painter.fill(pole, skin.card)
        painter.ring(
            pole, inside: Painter.rounded(Self.pole.insetBy(dx: 1, dy: 1), topLeft: 0, topRight: 4, bottomRight: 4, bottomLeft: 0),
            color: CutawayPalette.batteryPoleEdge(dark: painter.isDark))
        Self.icon(.mac, in: Self.mac, circle: skin.selectedItem, line: skin.selectedItemText, painter)
    }

    static func icon(_ icon: PartIcon, in node: CGRect, circle: iStatsCore.RGBColor, line: iStatsCore.RGBColor, _ painter: Painter) {
        let place = CGRect(x: node.minX + 12, y: node.minY + 12, width: 34, height: 34)
        painter.cell(place, radius: 17, color: circle)
        painter.stroke(icon.path(in: place.insetBy(dx: 7, dy: 7)), line, width: 1.7 * 20 / 24, cap: .round)
    }
}

// MARK: - Reading

/// What the battery picture shows. Two equal readings draw nothing.
struct BatteryReading: Equatable {
    /// Where the power goes. The boards have the first four.
    enum Flow: Equatable {
        /// The battery runs the Mac.
        case onBattery
        /// The charger runs the Mac and fills the battery.
        case charging(macWatts: Double, batteryWatts: Double)
        /// The charger runs the Mac alone: full, or on hold.
        case resting(macWatts: Double)
        /// The Mac takes more than arrives.
        case helping(arrivingWatts: Double, batteryWatts: Double)
        /// The readings contradict each other or are incomplete: only what arrives is certain.
        case unclear
    }

    let now: Date
    let macWatts: Double?
    let shares: PowerShares?
    let flow: Flow
    let charger: ChargerReading?
    /// Amber: the battery has been helping for a minute.
    let isTooWeak: Bool
    let unpluggedAt: Date?
    let charge: Double?
    /// Today's charge in percent, oldest first.
    let charges: [ChartPoint]
    let ahead: ChargeAhead
    let isOnHold: Bool
    let fullSince: Date?

    /// With nothing for this long, nobody knows how the charge went.
    static let longestGap: TimeInterval = 30 * 60
}

extension BatteryReading {
    /// - Parameters:
    ///   - charges: The charge in percent, oldest first.
    ///   - forecast: `BatteryForecast` for a Mac on its battery. While the battery helps a charger it is made here.
    ///   - cpuWatts: What the apps use. Left out, it is part of the rest.
    init(
        sample: PowerSample, at now: Date, charges: [ChartPoint], forecast: BatteryForecast? = nil,
        verdict: ChargerVerdict? = nil, cpuWatts: Double? = nil, gpuWatts: Double? = nil,
        unpluggedAt: Date? = nil, fullSince: Date? = nil
    ) {
        func usable(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
        // The picture moves on once a minute, not with every reading.
        let minute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
        let charge = usable(sample.charge).map { min($0, 100) }
        let isPlugged = sample.charger != nil || [.charging, .charged, .acConnected].contains(sample.state)
        let charger = isPlugged ? sample.charger ?? ChargerReading() : nil
        let flow = Self.flow(charger)
        // With a charger, `powerDrawWatts` may be what goes into the battery instead.
        // If the readings contradict each other, only the arriving watts are shown.
        let watts = flow == .unclear ? nil : usable(isPlugged ? charger?.macWatts : sample.powerDrawWatts ?? sample.systemWatts)

        var ahead = ChargeAhead.unknown
        if let charge {
            switch flow {
            case .onBattery:
                if let forecast { ahead = .empties(at: forecast.emptyDate) }
            case .helping(_, let helping):
                if let capacity = sample.currentMaxCapacity, let volts = usable(sample.voltageVolts), let forecast = BatteryForecast(
                    energyWattHours: Double(capacity) / 1000 * volts * charge / 100, drawWatts: helping, chargePercent: charge, date: now) {
                    ahead = .empties(at: forecast.emptyDate)
                }
            case .charging(_, let into):
                if let seconds = BatteryForecast.timeToFull(sample: sample, batteryWatts: into) { ahead = .fills(at: now.addingTimeInterval(seconds)) }
            case .resting: ahead = .stays
            case .unclear:
                if sample.state == .charged || sample.state == .acConnected { ahead = .stays }
            }
        }
        self.init(
            now: minute, macWatts: watts, shares: PowerShares(total: watts, cpu: cpuWatts, gpu: gpuWatts), flow: flow,
            charger: charger, isTooWeak: verdict?.needsAttention ?? false, unpluggedAt: isPlugged ? nil : unpluggedAt,
            charge: charge, charges: charges.filter { $0.timestamp < minute.timeIntervalSince1970 },
            ahead: ahead, isOnHold: ahead == .stays && (charge ?? 100) < 99, fullSince: fullSince)
    }

    private static func flow(_ charger: ChargerReading?) -> Flow {
        guard let charger else { return .onBattery }
        guard let split = charger.split, let arriving = charger.arrivingWatts else { return .unclear }
        // The same limit as the verdict: less is measuring error.
        if split.batteryWatts >= ChargerVerdictTracker.helpingWatts { return .charging(macWatts: split.macWatts, batteryWatts: split.batteryWatts) }
        if split.batteryWatts <= -ChargerVerdictTracker.helpingWatts { return .helping(arrivingWatts: arriving, batteryWatts: -split.batteryWatts) }
        return .resting(macWatts: split.macWatts)
    }

    var isPlugged: Bool { charger != nil }
    var window: ChargeWindow { ChargeWindow(now: now) }

    /// Today's charge up to now.
    var curve: CalmCurve {
        guard let charge else { return CalmCurve(points: [], from: window.start, to: now, steps: 1, longestGap: 1) }
        let points = charges + [ChartPoint(timestamp: now.timeIntervalSince1970, value: charge)]
        // Five minutes a step: enough for the corner where a charger is plugged in.
        return CalmCurve(
            points: points, from: window.start, to: window.end, steps: Int(ChargeWindow.hours * 12), longestGap: Self.longestGap,
            spread: 1, easing: 0)
    }

    /// The charge at any time in the picture, read or expected, and how high the line is there.
    func charge(at moment: Date) -> (percent: Double, line: Double)? {
        guard let charge else { return nil }
        if moment > now { return ahead.charge(at: moment, now: now, charge: charge).map { ($0, $0) } }
        var scrub = ScrubModel()
        let points = charges + [ChartPoint(timestamp: now.timeIntervalSince1970, value: charge)]
        scrub.point(at: moment.timeIntervalSince1970, on: "", points: points, longestGap: Self.longestGap)
        guard let read = scrub.reading(in: points, longestGap: Self.longestGap) else { return nil }
        return (read.value, curve.height(at: window.share(of: moment)) ?? read.value)
    }

    /// Everything a pointer can stop at: each reading, and any time of the forecast.
    var scrubPoints: [ChartPoint] {
        guard let charge else { return [] }
        let today = charges.filter { $0.timestamp >= window.start.timeIntervalSince1970 } + [ChartPoint(timestamp: now.timeIntervalSince1970, value: charge)]
        guard ahead != .unknown else { return today }
        return today + [ChartPoint(timestamp: window.end.timeIntervalSince1970, value: 0)]
    }

    // MARK: Words

    static func watts(_ watts: Double) -> String {
        let text = String(format: watts < 99.95 ? "%.1f" : "%.0f", watts)
        return (text.hasSuffix(".0") ? String(text.dropLast(2)) : text) + " W"
    }

    /// What the Mac uses, or what arrives if nothing else is certain.
    var headlineNumber: String {
        (macWatts ?? (flow == .unclear ? charger?.arrivingWatts : nil)).map { String(format: $0 < 99.95 ? "%.1f" : "%.0f", $0) } ?? "—"
    }

    /// The loud and the quiet line beside the number.
    func sentences(clock: (Date) -> String) -> (first: String, second: String?) {
        let first = macWatts == nil ? "What your Mac uses is not known." : "What your Mac is using."
        switch flow {
        case .onBattery:
            guard case .empties(let end) = ahead else { return (first, charge == nil ? nil : "Working out how long it lasts.") }
            return (first, "The battery lasts until about \(clock(end)).")
        case .charging:
            guard case .fills(let end) = ahead else { return (first, "The battery is charging.") }
            return (first, "Fully charged by \(clock(end)).")
        case .resting: return (first, "All of it comes from the charger.")
        case .helping: return (first, isTooWeak ? "More than the charger can give." : "The battery is helping.")
        case .unclear:
            guard charger?.arrivingWatts != nil else { return ("The charger is connected.", "Its power is not known.") }
            return ("Arriving from the charger.", "What your Mac uses is not known.")
        }
    }

    var chargerName: String {
        guard let charger else { return "No charger" }
        guard let size = charger.sizeWatts else { return charger.label }
        return Self.watts(size.rounded()) + " charger"
    }

    /// Longest first; the view takes the first that fits.
    func chargerDetails(clock: (Date) -> String) -> [String] {
        guard let charger else { return unpluggedAt.map { ["Unplugged \(clock($0))", "Since \(clock($0))"] } ?? ["Not connected"] }
        return [charger.arrivingWatts.map { Self.watts($0) + " arriving" } ?? "Connected"]
    }

    /// On the line from the charger to the Mac.
    var chargerWatts: String? {
        switch flow {
        case .charging(let watts, _), .resting(let watts), .helping(let watts, _): return Self.watts(watts)
        case .onBattery, .unclear: return nil
        }
    }

    /// Beside the line to or from the battery.
    var batteryText: String? {
        switch flow {
        case .onBattery: return macWatts.map { Self.watts($0) + " from the battery" } ?? "From the battery"
        case .charging(_, let watts): return Self.watts(watts) + " into the battery"
        case .helping(_, let watts): return Self.watts(watts) + " from the battery"
        case .resting: return isOnHold ? "Charging on hold" : "Battery resting"
        case .unclear: return nil
        }
    }

    /// Inside the shell on the right.
    func timeLeft(clock: (Date) -> String) -> (strong: String, quiet: String)? {
        guard let charge else { return nil }
        switch ahead {
        case .unknown: return nil
        case .empties(let end):
            return PanelSentences.duration(end.timeIntervalSince(now)).map { ($0, isPlugged ? "left, plugged in" : "left") }
        case .fills(let end): return PanelSentences.duration(end.timeIntervalSince(now)).map { ($0, "until full") }
        case .stays:
            if isOnHold { return ("On hold", "at \(Int(charge.rounded()))%") }
            return ("Full", fullSince.map { "since \(clock($0))" } ?? "plugged in")
        }
    }
}

// MARK: - Live layer

/// The two lines of power, the bars in the cards, and the charge with its forecast.
enum BatteryFlow {
    static let area = CGRect(x: 0, y: 118, width: 420, height: 242)

    /// What the drawing needs of a reading, so that words alone do not draw it again.
    struct Shown: Equatable {
        let flow: BatteryReading.Flow?
        let isPlugged: Bool
        let isTooWeak: Bool
        /// The part of its size that the charger gives.
        let chargerShare: Double?
        let segments: [PowerShares.Segment]
        let now: Date
        let charge: Double?
        let curve: CalmCurve
        let ahead: ChargeAhead

        init(_ reading: BatteryReading?) {
            // The picture shows which way the power runs, not how much.
            flow = reading.map {
                switch $0.flow {
                case .onBattery: return .onBattery
                case .charging: return .charging(macWatts: 0, batteryWatts: 0)
                case .resting: return .resting(macWatts: 0)
                case .helping: return .helping(arrivingWatts: 0, batteryWatts: 0)
                case .unclear: return .unclear
                }
            }
            isPlugged = reading?.isPlugged ?? false
            isTooWeak = reading?.isTooWeak ?? false
            if let arriving = reading?.charger?.arrivingWatts, let size = reading?.charger?.sizeWatts, size > 0 {
                chargerShare = min(1, max(0, arriving / size))
            } else { chargerShare = nil }
            segments = reading?.shares?.segments(width: BatteryFlow.barWidth) ?? []
            now = reading?.now ?? .distantPast
            charge = reading?.charge
            curve = reading?.curve ?? CalmCurve(points: [], from: .distantPast, to: .distantPast, steps: 1, longestGap: 1)
            ahead = reading?.ahead ?? .unknown
        }
    }

    static let barWidth = 137.0

    static func y(_ charge: Double) -> CGFloat { BatteryArt.plot.minY + 15 + (100 - charge) / 100 * (BatteryArt.plot.height - 15) }
    static func x(_ share: Double) -> CGFloat { BatteryArt.plot.minX + share * BatteryArt.plot.width }

    static func draw(_ shown: Shown, with painter: Painter) {
        let skin = CutawayPalette.Skin(for: BatteryArt.destination, dark: painter.isDark)
        let amber = CutawayPalette.attention(dark: painter.isDark)
        // Only between the cards, which lie over the ends on the boards.
        let between = CGMutablePath()
        between.addRect(CGRect(x: BatteryArt.charger.maxX, y: 122, width: BatteryArt.mac.minX - BatteryArt.charger.maxX, height: 78))
        between.addRect(CGRect(x: 0, y: 200, width: 420, height: 30))
        painter.within(between) { links(shown, skin, amber, painter) }

        BatteryArt.icon(
            .plug, in: BatteryArt.charger, circle: shown.isPlugged ? (shown.isTooWeak ? amber : skin.selectedItem) : skin.track,
            line: shown.isPlugged ? skin.selectedItemText : skin.secondTextOnCard, painter)
        let bar = CGRect(x: BatteryArt.charger.minX + 12, y: 182, width: barWidth, height: 5)
        painter.cell(bar, radius: 3, color: skin.track)
        if let share = shown.chargerShare, share > 0 {
            painter.cell(CGRect(x: bar.minX, y: bar.minY, width: max(5, bar.width * share), height: 5), radius: 3, color: skin.accent)
        }
        uses(shown.segments, at: CGPoint(x: BatteryArt.mac.minX + 12, y: 182), skin, painter)
        painter.within(Painter.rounded(BatteryArt.plot, BatteryArt.plotRadius)) { charge(shown, skin, painter) }
    }

    private static func links(_ shown: Shown, _ skin: CutawayPalette.Skin, _ amber: iStatsCore.RGBColor, _ painter: Painter) {
        func link(_ from: CGPoint, _ to: CGPoint, isActive: Bool, width: CGFloat, color: iStatsCore.RGBColor? = nil) {
            let path = CGMutablePath()
            path.move(to: from)
            path.addLine(to: to)
            guard isActive else {
                painter.stroke(path, skin.text.withAlpha(0.22), width: 1.5, dash: [0.1, 6], cap: .round)
                return
            }
            let color = color ?? skin.accent
            painter.stroke(path, color.withAlpha(0.2), width: width, cap: .round)
            // The dots stand still, where the boards draw them. They run from the first point to the second.
            painter.stroke(path, color, width: min(4, width / 2), dash: [0.1, 8], cap: .round)
        }
        var (toBattery, fromBattery) = (false, false)
        switch shown.flow {
        case .charging: toBattery = true
        case .onBattery, .helping: fromBattery = true
        default: break
        }
        link(CGPoint(x: 184, y: 161), CGPoint(x: 236, y: 161), isActive: shown.isPlugged, width: 8)
        link(CGPoint(x: 96, y: 204), CGPoint(x: 96, y: 226), isActive: toBattery, width: 10)
        link(CGPoint(x: 324, y: 226), CGPoint(x: 324, y: 204), isActive: fromBattery, width: 8, color: shown.isTooWeak ? amber : nil)
    }

    private static func uses(_ segments: [PowerShares.Segment], at origin: CGPoint, _ skin: CutawayPalette.Skin, _ painter: Painter) {
        if segments.isEmpty { painter.cell(CGRect(x: origin.x, y: origin.y, width: barWidth, height: 5), radius: 3, color: skin.track) }
        for (index, segment) in segments.enumerated() {
            let (left, right): (CGFloat, CGFloat) = (index == 0 ? 2.5 : 1, index == segments.count - 1 ? 2.5 : 1)
            let color: iStatsCore.RGBColor
            switch segment.kind {
            case .cpu: color = skin.appTones[0]
            case .gpu: color = skin.appTones[1]
            case .rest: color = skin.quietTone
            }
            painter.fill(Painter.rounded(
                CGRect(x: origin.x + segment.x, y: origin.y, width: segment.width, height: 5),
                topLeft: left, topRight: right, bottomRight: right, bottomLeft: left), color)
        }
    }

    private static func charge(_ shown: Shown, _ skin: CutawayPalette.Skin, _ painter: Painter) {
        guard let charge = shown.charge else { return }
        let plot = BatteryArt.plot, dark = painter.isDark
        let window = ChargeWindow(now: shown.now)
        let now = CGPoint(x: x(window.share(of: shown.now)), y: y(charge))

        for run in shown.curve.runs where run.count > 1 {
            let area = line(run)
            area.addLine(to: CGPoint(x: x(run[run.count - 1].x), y: plot.maxY))
            area.addLine(to: CGPoint(x: x(run[0].x), y: plot.maxY))
            area.closeSubpath()
            painter.fillDown(area, CutawayPalette.chargeFill(dark: dark))
        }
        if let ahead = ahead(shown, from: now, window) {
            let area = ahead.mutableCopy() ?? CGMutablePath()
            area.addLine(to: CGPoint(x: area.currentPoint.x, y: plot.maxY))
            area.addLine(to: CGPoint(x: now.x, y: plot.maxY))
            area.closeSubpath()
            painter.fillDown(area, CutawayPalette.forecastFill(dark: dark))
            painter.stroke(ahead, skin.accent, width: 2, dash: [1, 6], cap: .round)
        }
        for run in shown.curve.runs where run.count > 1 { painter.stroke(line(run), CutawayPalette.chargeLine(dark: dark), width: 2) }

        func circle(_ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: now.x - radius, y: now.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }
        painter.fill(circle(13), CutawayPalette.chargeMarkerHalo(dark: dark))
        painter.fill(circle(6.5), PaletteContrast.white)
        painter.stroke(circle(6.5), CutawayPalette.chargeMarkerRing(dark: dark), width: 2)
    }

    private static func line(_ run: [LiveChartMath.Point2D]) -> CGMutablePath {
        let path = CGMutablePath()
        path.addCurve(through: run.map { CGPoint(x: x($0.x), y: y($0.y)) })
        return path
    }

    private static func ahead(_ shown: Shown, from now: CGPoint, _ window: ChargeWindow) -> CGPath? {
        let path = CGMutablePath(), right = BatteryArt.plot.maxX
        path.move(to: now)
        switch shown.ahead {
        case .unknown: return nil
        case .stays: path.addLine(to: CGPoint(x: right, y: now.y))
        case .empties(let end): path.addLine(to: CGPoint(x: max(now.x + 1, x(window.share(of: end))), y: BatteryArt.plot.maxY))
        case .fills:
            guard let bend = shown.ahead.bend(now: shown.now, charge: shown.charge ?? 0, in: window) else { return nil }
            func point(_ point: LiveChartMath.Point2D) -> CGPoint { CGPoint(x: x(point.x), y: y(point.y)) }
            path.addCurve(to: point(bend.end), control1: point(bend.control1), control2: point(bend.control2))
            if path.currentPoint.x < right { path.addLine(to: CGPoint(x: right, y: path.currentPoint.y)) }
        }
        return path
    }
}

// MARK: - Picture

struct BatteryPicture: View {
    /// Nil until the first reading.
    let reading: BatteryReading?
    var problem: String?
    /// The moment pointed at, which the whole panel shows.
    @Binding var scrub: ScrubModel
    var height: CGFloat = Cutaway.Size.panelHeight
    var cache: PictureCache = .shared

    static let chart = "charge"
    private let colors = Cutaway.colors(for: BatteryArt.destination)
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        LayeredPicture(
            art: BatteryArt(), size: CGSize(width: Cutaway.Size.panelWidth, height: height), ground: colors.base, cache: cache
        ) {
            ZStack(alignment: .topLeading) {
                headline
                ReadingLayer(area: BatteryFlow.area, shown: BatteryFlow.Shown(reading), draw: BatteryFlow.draw)
                    .at(BatteryFlow.area).accessibilityHidden(true)
                node(BatteryArt.charger, reading?.chargerName ?? "Charger", reading?.chargerDetails(clock: clock) ?? ["—"])
                if let watts = reading?.chargerWatts {
                    strong(watts).at(CGRect(x: 180, y: 136, width: 64, height: 16), .center)
                        .accessibilityLabel("\(watts) from the charger to this Mac")
                }
                node(BatteryArt.mac, "This Mac", [reading?.macWatts.map { BatteryReading.watts($0) + " in use" } ?? (reading?.flow == .unclear ? "Not known" : "—")])
                if let reading { batteryLine(reading) }
                if let reading { shell(reading) }
            }
            .frame(width: Cutaway.Size.panelWidth, height: height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    private func clock(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    private var headline: some View {
        let lines = reading?.sentences(clock: clock)
        return PictureHeadline(
            number: problem == nil ? reading?.headlineNumber ?? "—" : "—", unit: "W",
            first: problem ?? lines?.first ?? "Taking the first reading.", second: problem == nil ? lines?.second : nil,
            spoken: "Power, \(problem == nil ? reading?.headlineNumber ?? "no reading" : "no reading") watts", colors: colors)
    }

    private func strong(_ text: String) -> some View {
        Text(text).style(Cutaway.Typography.bodyStrong).monospacedDigit().foregroundStyle(colors.text).lineLimit(1).fixedSize()
    }

    private func node(_ card: CGRect, _ name: String, _ details: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).style(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 17)
            ViewThatFits(in: .horizontal) {
                ForEach(details, id: \.self) {
                    Text($0).style(Cutaway.Typography.smallNumber).foregroundStyle(colors.secondTextOnLight).frame(height: 17)
                }
            }
        }
        .lineLimit(1)
        .at(CGRect(x: card.minX + 56, y: card.minY + 12, width: card.width - 62, height: 34))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(details.first ?? "")")
    }

    @ViewBuilder
    private func batteryLine(_ reading: BatteryReading) -> some View {
        if let text = reading.batteryText {
            switch reading.flow {
            case .charging: strong(text).at(CGRect(x: 110, y: 207, width: 200, height: 16), .leading)
            case .onBattery, .helping: strong(text).at(CGRect(x: 112, y: 207, width: 200, height: 16), .trailing)
            case .resting, .unclear:
                Text(text).style(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight)
                    .at(CGRect(x: 22, y: 207, width: 200, height: 16), .leading)
            }
        }
    }

    // MARK: Charge

    private func shell(_ reading: BatteryReading) -> some View {
        let plot = BatteryArt.plot
        let percent = reading.charge.map { "\(Int($0.rounded()))%" } ?? "—"
        let time = reading.timeLeft(clock: clock)
        var isAtTop = true
        switch reading.ahead {
        case .fills: isAtTop = false
        // Below the level line, or above it when that is as low as the words.
        case .stays: isAtTop = (reading.charge ?? 0) < 58
        default: break
        }
        return ZStack(alignment: .topLeading) {
            Text(percent).style(Cutaway.Typography.chargeNumber).foregroundStyle(colors.text).fixedSize()
                .at(CGRect(x: 36, y: 303, width: 120, height: 38), .leading)
            if let time {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(time.strong).style(Cutaway.Typography.chargeTime).foregroundStyle(colors.text).frame(height: 20)
                    Text(time.quiet).style(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight).frame(height: 16)
                }
                .lineLimit(1)
                .at(CGRect(x: 258, y: isAtTop ? 248 : 302, width: 120, height: 36), .trailing)
            }
            axis(reading)
            Color.clear.contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let moment = reading.window.date(atShare: point.x / plot.width)
                        scrub.point(at: moment.timeIntervalSince1970, on: Self.chart, points: reading.scrubPoints, longestGap: BatteryReading.longestGap)
                    case .ended: scrub.leave(Self.chart)
                    }
                }
                .at(plot)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery")
        .accessibilityValue([
            reading.charge == nil ? "Charge not known" : "\(percent) charged", time.map { "\($0.strong) \($0.quiet)" }, ending(reading),
        ].compactMap { $0 }.joined(separator: ", "))
    }

    private func ending(_ reading: BatteryReading) -> String? {
        guard case .empties(let end) = reading.ahead else { return nil }
        return "empty \(clock(end))"
    }

    @ViewBuilder
    private func axis(_ reading: BatteryReading) -> some View {
        let plot = BatteryArt.plot, window = reading.window
        let moment = scrub.moment.map { Date(timeIntervalSince1970: $0) }.flatMap { $0 >= window.start && $0 <= window.end ? $0 : nil }
        let shown = moment.flatMap { moment in reading.charge(at: moment).map { (moment, $0) } }
        let isAhead = moment.map { $0 > reading.now } ?? false
        quiet(clock(window.start)).at(CGRect(x: 23, y: 360, width: 80, height: 16), .leading)
        // Pointing at the forecast names its time, which then has the place of the end.
        if !isAhead {
            if case .empties(let end) = reading.ahead {
                // Never so far left that it meets the time beside it.
                quiet("empty \(clock(end))")
                    .at(CGRect(x: 21, y: 360, width: min(plot.width, max(300, window.share(of: end) * plot.width + 26)), height: 16), .trailing)
            } else {
                quiet(clock(window.end)).at(CGRect(x: 289, y: 360, width: 100, height: 16), .trailing)
            }
        }
        let share = window.share(of: moment ?? reading.now)
        let middle = min(300, max(58, share * plot.width))
        Text(label(reading, moment, shown?.1.percent)).style(Cutaway.Typography.smallNumberStrong)
            .foregroundStyle(colors.text).fixedSize()
            .at(CGRect(x: 21 + middle - 100, y: 360, width: 200, height: 16), .center)
        if let (moment, charge) = shown {
            ZStack(alignment: .topLeading) {
                Rectangle().fill(colors.text).at(CGRect(x: window.share(of: moment) * plot.width - 0.625, y: 0, width: 1.25, height: plot.height))
                ScrubDot(color: colors.text, edge: colors.solidCard, radius: 5)
                    .position(x: window.share(of: moment) * plot.width, y: BatteryFlow.y(charge.line) - plot.minY)
            }
            .frame(width: plot.width, height: plot.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: BatteryArt.plotRadius))
            .at(plot)
        }
    }

    private func label(_ reading: BatteryReading, _ moment: Date?, _ percent: Double?) -> String {
        guard let moment else { return reading.charge.map { "Now, \(Int($0.rounded()))%" } ?? "Now" }
        guard let percent else { return "\(clock(moment)), not recorded" }
        return "\(clock(moment)), \(moment > reading.now ? "about " : "")\(Int(percent.rounded()))%"
    }

    private func quiet(_ text: String) -> some View {
        Text(text).style(Cutaway.Typography.smallNumber).foregroundStyle(colors.secondTextOnLight).lineLimit(1).fixedSize()
    }
}

// MARK: - Shared by Battery, Network and Disk

/// One image per reading in a Core Animation layer, like the cores of the CPU picture.
struct ReadingLayer<Shown: Equatable>: NSViewRepresentable {
    /// In the coordinates of the picture, which `draw` uses too.
    let area: CGRect
    let shown: Shown
    let draw: (Shown, Painter) -> Void

    init(area: CGRect, shown: Shown, draw: @escaping (Shown, Painter) -> Void) {
        self.area = area
        self.shown = shown
        self.draw = draw
    }

    func makeNSView(context: Context) -> ReadingLayerView { ReadingLayerView() }

    func updateNSView(_ view: ReadingLayerView, context: Context) {
        let isDark = context.environment.colorScheme == .dark, scale = context.environment.displayScale
        view.show(Key(shown: shown, isDark: isDark, scale: scale, area: area), scale: scale) {
            Self.image(shown, area: area, scale: scale, isDark: isDark, draw: draw)
        }
    }

    static func image(_ shown: Shown, area: CGRect, scale: CGFloat, isDark: Bool, draw: (Shown, Painter) -> Void) -> CGImage? {
        Painter.image(size: area.size, scale: scale, isDark: isDark, isOpaque: false) { painter in
            painter.context.translateBy(x: -area.minX, y: -area.minY)
            draw(shown, painter)
        }
    }

    private struct Key: Equatable {
        let shown: Shown
        let isDark: Bool
        let scale: CGFloat
        let area: CGRect
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ReadingLayerView, context: Context) -> CGSize? { area.size }
}

final class ReadingLayerView: NSView {
    private var isShown: ((Any) -> Bool)?
    private var image: CGImage?
    /// How often this layer was drawn. Tests watch it.
    private(set) var changeCount = 0

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show<Key: Equatable>(_ key: Key, scale: CGFloat, draw: () -> CGImage?) {
        guard isShown?(key) != true else { return }
        isShown = { $0 as? Key == key }
        changeCount += 1
        image = draw()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = scale
        layer?.contents = image
        CATransaction.commit()
    }

    /// Not used on screen, where the layer holds the image. Only for a view that is drawn into a bitmap.
    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.current?.cgContext.draw(image, in: bounds)
    }
}

/// The large number with its unit, and two lines beside it, as in every picture with a headline.
struct PictureHeadline: View {
    let number: String
    let unit: String
    let first: String
    let second: String?
    let spoken: String
    let colors: Cutaway.Colors

    var body: some View {
        HStack(alignment: .bottom, spacing: 15) {
            HStack(alignment: .firstTextBaseline, spacing: unit.count > 1 ? 6 : 2) {
                Text(number).style(Cutaway.Typography.mainNumber).foregroundStyle(colors.text)
                Text(unit).style(unit.count > 1 ? Cutaway.Typography.mainUnit : Cutaway.Typography.mainUnitSymbol)
                    .foregroundStyle(colors.secondTextOnLight)
            }
            .fixedSize()
            .frame(height: 62)
            .padding(.leading, -2)
            .offset(y: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            // A long sentence may take both lines. Better one whole sentence than two that are cut off.
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(first).style(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 19)
                    if let second {
                        Text(second).style(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight).frame(height: 19)
                    }
                }
                .lineLimit(1)
                Text(first).style(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text)
                    .lineLimit(2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 3)
        }
        // 6 pt more than on the boards: the rounded digits are wider there than in Chrome.
        .at(CGRect(x: 22, y: 48, width: 384, height: 60), .bottomLeading)
    }
}

/// The dot on a line at the moment pointed at.
struct ScrubDot: View {
    let color: Color
    let edge: Color
    let radius: CGFloat

    var body: some View {
        Circle().fill(color).overlay(Circle().stroke(edge, lineWidth: 2)).frame(width: 2 * radius, height: 2 * radius)
    }
}

/// The line icons of the boards (`lib.js`, `part4.js`), in a square of 24.
enum PartIcon {
    case plug, mac, down, up, cross

    func path(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        func line(_ points: (CGFloat, CGFloat)...) { path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }) }
        switch self {
        case .plug:
            line((9, 3), (9, 8))
            line((15, 3), (15, 8))
            path.move(to: CGPoint(x: 6.5, y: 11.5))
            path.addLine(to: CGPoint(x: 6.5, y: 8))
            path.addLine(to: CGPoint(x: 17.5, y: 8))
            path.addLine(to: CGPoint(x: 17.5, y: 11.5))
            path.addArc(center: CGPoint(x: 12, y: 11.5), radius: 5.5, startAngle: 0, endAngle: .pi, clockwise: false)
            path.closeSubpath()
            line((12, 17), (12, 21))
        case .mac:
            path.addPath(Painter.rounded(CGRect(x: 4.5, y: 5, width: 15, height: 10.5), 2))
            line((2.5, 18.8), (21.5, 18.8))
        case .down:
            line((12, 5), (12, 19))
            line((6, 13), (12, 19), (18, 13))
        case .up:
            line((12, 19), (12, 5))
            line((6, 11), (12, 5), (18, 11))
        case .cross:
            line((6.5, 6.5), (17.5, 17.5))
            line((17.5, 6.5), (6.5, 17.5))
        }
        var place = CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 24, y: rect.height / 24)
        return path.copy(using: &place) ?? path
    }

    func view(size: CGFloat, lineWidth: CGFloat) -> some View {
        Path(path(in: CGRect(x: 0, y: 0, width: size, height: size)))
            .stroke(style: StrokeStyle(lineWidth: lineWidth * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension CGMutablePath {
    /// The one curve of every chart, through points whose x rises.
    func addCurve(through points: [CGPoint]) {
        guard let first = points.first else { return }
        move(to: first)
        for segment in SmoothCurve.segments(points.map { .init(x: $0.x, y: $0.y) }) {
            addCurve(
                to: CGPoint(x: segment.end.x, y: segment.end.y), control1: CGPoint(x: segment.control1.x, y: segment.control1.y),
                control2: CGPoint(x: segment.control2.x, y: segment.control2.y))
        }
    }
}

extension View {
    /// At a fixed place, counted from the top left like the boards.
    func at(_ rect: CGRect, _ alignment: Alignment = .topLeading) -> some View {
        frame(width: rect.width, height: rect.height, alignment: alignment).offset(x: rect.minX, y: rect.minY)
    }
}

extension Text {
    func style(_ style: Cutaway.Typography.Style) -> Text { font(style.font).tracking(style.tracking) }
}
