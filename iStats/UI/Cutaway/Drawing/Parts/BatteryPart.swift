import SwiftUI
import iStatsCore

/// The Battery picture: charger, Mac and battery with the power between them, and today's charge with its forecast.
/// Measures are those of the boards `A-Battery`, `-Charging`, `-Plugged` and `-Weak`.
struct BatteryArt: PictureArt {
    static let destination = PanelDestination.category(.power)
    let layout: BatteryLayout

    let id = "battery"

    init(stage: PictureStage) { layout = BatteryLayout(stage) }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        for node in [layout.charger, layout.mac] { painter.card(node, radius: min(26, node.height / 2), of: Self.destination) }
        painter.card(layout.shell, radius: layout.shellRadius, of: Self.destination)
        let skin = CutawayPalette.Skin(for: Self.destination, dark: painter.isDark)
        let pole = Painter.rounded(layout.pole, topLeft: 1, topRight: 5, bottomRight: 5, bottomLeft: 1)
        painter.fill(pole, skin.card)
        painter.ring(
            pole, inside: Painter.rounded(layout.pole.insetBy(dx: 1, dy: 1), topLeft: 0, topRight: 4, bottomRight: 4, bottomLeft: 0),
            color: CutawayPalette.batteryPoleEdge(dark: painter.isDark))
        Self.icon(.mac, in: layout.icon(in: layout.mac), circle: skin.selectedItem, line: skin.selectedItemText, painter)
    }

    static func icon(_ icon: PartIcon, in place: CGRect, circle: iStatsCore.RGBColor, line: iStatsCore.RGBColor, _ painter: Painter) {
        painter.cell(place, radius: 17, color: circle)
        painter.stroke(icon.path(in: place.insetBy(dx: 7, dy: 7)), line, width: 1.7 * 20 / 24, cap: .round)
    }
}

/// The places of the board, closer together on a low screen. There the bars and the words between the cards go first.
struct BatteryLayout: Hashable {
    let height: CGFloat
    let isCompact: Bool

    init(_ stage: PictureStage) {
        height = stage.height
        isCompact = stage.height - 249 < 80
    }

    var cardHeight: CGFloat { isCompact ? 48 : 78 }
    var margin: CGFloat { isCompact ? 7 : 12 }
    var charger: CGRect { CGRect(x: 14, y: 122, width: 164, height: cardHeight) }
    var mac: CGRect { charger.offsetBy(dx: 228, dy: 0) }
    var shell: CGRect {
        let top = charger.maxY + (isCompact ? 8 : 30)
        return CGRect(x: 14, y: top, width: 384, height: height - 19 - top)
    }
    var shellRadius: CGFloat { min(30, shell.height / 2) }
    var pole: CGRect { CGRect(x: 400, y: shell.midY - min(16, shell.height / 4), width: 6, height: min(32, shell.height / 2)) }
    /// The charge, inside the shell.
    var plot: CGRect { shell.insetBy(dx: 7, dy: 7) }
    var plotRadius: CGFloat { shellRadius - 7 }
    /// Above a full charge.
    var headroom: CGFloat { plot.height < 90 ? 8 : 15 }
    var axis: CGFloat { height - 17 }

    func icon(in card: CGRect) -> CGRect { CGRect(x: card.minX + 12, y: card.minY + margin, width: 34, height: 34) }
    func words(in card: CGRect) -> CGRect { CGRect(x: card.minX + 56, y: card.minY + margin, width: card.width - 62, height: 34) }
    func bar(in card: CGRect) -> CGRect { CGRect(x: card.minX + 12, y: card.minY + 60, width: BatteryFlow.barWidth, height: 5) }
    var linkWatts: CGRect { CGRect(x: 180, y: charger.midY - 25, width: 64, height: 16) }
    var percent: CGRect { CGRect(x: 36, y: shell.maxY - min(55, (shell.height + 38) / 2), width: 120, height: 38) }
    /// Two lines, or the first alone where only that fits.
    var showsSecondLine: Bool { plot.height >= 90 }
    func time(isAtTop: Bool) -> CGRect {
        let height: CGFloat = showsSecondLine ? 36 : 20
        return CGRect(x: 258, y: isAtTop ? shell.minY + (showsSecondLine ? 18 : 9) : shell.maxY - height - (showsSecondLine ? 20 : 9), width: 120, height: height)
    }

    func y(_ charge: Double) -> CGFloat { plot.minY + headroom + (100 - charge) / 100 * (plot.height - headroom) }
    func x(_ share: Double) -> CGFloat { plot.minX + share * plot.width }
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
    var headlineNumber: String? {
        (macWatts ?? (flow == .unclear ? charger?.arrivingWatts : nil)).map { String(format: $0 < 99.95 ? "%.1f" : "%.0f", $0) }
    }

    /// The loud and the quiet line beside the number. The last word is a shorter second line, for clocks with AM and PM.
    func sentences(clock: (Date) -> String) -> (first: String, second: String?, short: String?) {
        let (first, second) = lines(clock: clock)
        guard flow == .onBattery, case .empties(let end) = ahead else { return (first, second, nil) }
        return (first, second, "It lasts until about \(clock(end)).")
    }

    private func lines(clock: (Date) -> String) -> (first: String, second: String?) {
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

    /// Above the falling line, below a rising or level one, or above that too when it is as low as the words.
    var timeIsAtTop: Bool {
        switch ahead {
        case .fills: return false
        case .stays: return (charge ?? 0) < 58
        case .empties, .unknown: return true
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
    /// From the cards down to the end of the shell.
    static func area(_ layout: BatteryLayout) -> CGRect { CGRect(x: 0, y: 118, width: 420, height: layout.shell.maxY - 116) }

    /// What the drawing needs of a reading, so that words alone do not draw it again.
    struct Shown: Hashable {
        let layout: BatteryLayout
        let isPaused: Bool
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

        func hash(into hasher: inout Hasher) {
            hasher.combine(layout)
            hasher.combine(now)
            hasher.combine(charge)
        }

        init(_ reading: BatteryReading?, stage: PictureStage) {
            layout = BatteryLayout(stage)
            isPaused = stage.moment == .paused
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

    static func draw(_ shown: Shown, with painter: Painter) { painter.dimmed(if: shown.isPaused) { drawReading(shown, painter) } }

    private static func drawReading(_ shown: Shown, _ painter: Painter) {
        let layout = shown.layout
        let skin = CutawayPalette.Skin(for: BatteryArt.destination, dark: painter.isDark)
        let amber = CutawayPalette.attention(dark: painter.isDark)
        // Only between the cards, which lie over the ends on the boards.
        for between in betweenCards(layout) { painter.within(CGPath(rect: between, transform: nil)) { links(shown, skin, amber, painter) } }

        BatteryArt.icon(
            .plug, in: layout.icon(in: layout.charger), circle: shown.isPlugged ? (shown.isTooWeak ? amber : skin.selectedItem) : skin.track,
            line: shown.isPlugged ? skin.selectedItemText : skin.secondTextOnCard, painter)
        if !layout.isCompact {
            let bar = layout.bar(in: layout.charger)
            painter.cell(bar, radius: 3, color: skin.track)
            if let share = shown.chargerShare, share > 0 {
                painter.cell(CGRect(x: bar.minX, y: bar.minY, width: max(5, bar.width * share), height: 5), radius: 3, color: skin.accent)
            }
            uses(shown.segments, at: layout.bar(in: layout.mac).origin, skin, painter)
        }
        painter.within(Painter.rounded(layout.plot, layout.plotRadius)) { charge(shown, skin, painter) }
    }

    static func betweenCards(_ layout: BatteryLayout) -> [CGRect] {
        let across = CGRect(x: layout.charger.maxX, y: layout.charger.minY, width: layout.mac.minX - layout.charger.maxX, height: layout.cardHeight)
        return layout.isCompact ? [across] : [across, CGRect(x: 80, y: layout.charger.maxY, width: 260, height: 30)]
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
        link(CGPoint(x: 184, y: shown.layout.charger.midY), CGPoint(x: 236, y: shown.layout.charger.midY), isActive: shown.isPlugged, width: 8)
        guard !shown.layout.isCompact else { return }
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
        let layout = shown.layout, plot = layout.plot, dark = painter.isDark
        let window = ChargeWindow(now: shown.now)
        let now = CGPoint(x: layout.x(window.share(of: shown.now)), y: layout.y(charge))

        for run in shown.curve.runs where run.count > 1 {
            let area = line(run, layout)
            area.addLine(to: CGPoint(x: layout.x(run[run.count - 1].x), y: plot.maxY))
            area.addLine(to: CGPoint(x: layout.x(run[0].x), y: plot.maxY))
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
        for run in shown.curve.runs where run.count > 1 { painter.stroke(line(run, layout), CutawayPalette.chargeLine(dark: dark), width: 2) }

        func circle(_ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: now.x - radius, y: now.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }
        painter.fill(circle(13), CutawayPalette.chargeMarkerHalo(dark: dark))
        painter.fill(circle(6.5), PaletteContrast.white)
        painter.stroke(circle(6.5), CutawayPalette.chargeMarkerRing(dark: dark), width: 2)
    }

    private static func line(_ run: [LiveChartMath.Point2D], _ layout: BatteryLayout) -> CGMutablePath {
        let path = CGMutablePath()
        path.addCurve(through: run.map { CGPoint(x: layout.x($0.x), y: layout.y($0.y)) })
        return path
    }

    private static func ahead(_ shown: Shown, from now: CGPoint, _ window: ChargeWindow) -> CGPath? {
        let path = CGMutablePath(), layout = shown.layout, right = layout.plot.maxX
        path.move(to: now)
        switch shown.ahead {
        case .unknown: return nil
        case .stays: path.addLine(to: CGPoint(x: right, y: now.y))
        case .empties(let end): path.addLine(to: CGPoint(x: max(now.x + 1, layout.x(window.share(of: end))), y: layout.plot.maxY))
        case .fills:
            guard let bend = shown.ahead.bend(now: shown.now, charge: shown.charge ?? 0, in: window) else { return nil }
            func point(_ point: LiveChartMath.Point2D) -> CGPoint { CGPoint(x: layout.x(point.x), y: layout.y(point.y)) }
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
    var stage = PictureStage.full(BatteryArt.destination)
    /// The moment pointed at, which the whole panel shows.
    @Binding var scrub: ScrubModel
    var cache: PictureCache = .shared

    static let chart = "charge"
    private let colors = Cutaway.colors(for: BatteryArt.destination)
    private var layout: BatteryLayout { BatteryLayout(stage) }
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let reading = stage.showsReading ? reading : nil, layout = layout
        LayeredPicture(art: BatteryArt(stage: stage), size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                headline.accessibilitySortPriority(9)
                if stage.showsDrawing {
                    PictureLiveLayer(reading: BatteryFlow.Shown(reading, stage: stage), area: BatteryFlow.area(layout), draw: BatteryFlow.draw)
                        .place(BatteryFlow.area(layout)).accessibilityHidden(true)
                    node(layout.charger, reading?.chargerName ?? "Charger", reading?.chargerDetails(clock: clock) ?? ["—"])
                        .accessibilitySortPriority(8)
                    if let watts = reading?.chargerWatts {
                        strong(watts).place(layout.linkWatts, alignment: .center)
                            .accessibilityLabel("\(watts) from the charger to this Mac").accessibilitySortPriority(7)
                    }
                    node(layout.mac, "This Mac", [reading?.macWatts.map { BatteryReading.watts($0) + " in use" } ?? (reading?.flow == .unclear ? "Not known" : "—")])
                        .accessibilitySortPriority(6)
                    if let reading {
                        if !layout.isCompact { batteryLine(reading).accessibilitySortPriority(5) }
                        shell(reading).accessibilitySortPriority(4)
                    }
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    private func clock(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    @ViewBuilder
    private var headline: some View {
        if stage.moment == .live, let reading {
            BatteryHeadline(number: reading.headlineNumber, lines: reading.sentences(clock: clock), colors: colors)
        } else {
            PictureHeadline(
                stage: stage, number: reading?.headlineNumber, unit: "W", sentence: "What your Mac uses is not known.",
                spokenValue: reading?.headlineNumber.map { "Power, \($0) watts" })
        }
    }

    private func strong(_ text: String) -> some View {
        Text(text).cutaway(Cutaway.Typography.bodyStrong).monospacedDigit().foregroundStyle(colors.text).lineLimit(1).fixedSize()
    }

    private func node(_ card: CGRect, _ name: String, _ details: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 17)
            ViewThatFits(in: .horizontal) {
                ForEach(details, id: \.self) {
                    Text($0).cutaway(Cutaway.Typography.smallNumber).foregroundStyle(colors.secondTextOnLight).frame(height: 17)
                }
            }
        }
        .lineLimit(1)
        .place(layout.words(in: card))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(details.first.map { $0 == "—" ? "no reading" : $0 } ?? "")")
    }

    @ViewBuilder
    private func batteryLine(_ reading: BatteryReading) -> some View {
        if let text = reading.batteryText {
            switch reading.flow {
            case .charging: strong(text).place(CGRect(x: 110, y: 207, width: 200, height: 16), alignment: .leading)
            case .onBattery, .helping: strong(text).place(CGRect(x: 112, y: 207, width: 200, height: 16), alignment: .trailing)
            case .resting, .unclear:
                Text(text).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight)
                    .place(CGRect(x: 22, y: 207, width: 200, height: 16), alignment: .leading)
            }
        }
    }

    // MARK: Charge

    private func shell(_ reading: BatteryReading) -> some View {
        let layout = layout, plot = layout.plot
        let percent = reading.charge.map { "\(Int($0.rounded()))%" } ?? "—"
        let time = reading.timeLeft(clock: clock)
        return ZStack(alignment: .topLeading) {
            Text(percent).cutaway(Cutaway.Typography.chargeNumber).foregroundStyle(colors.text).fixedSize()
                .place(layout.percent, alignment: .leading)
            if let time {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(time.strong).cutaway(Cutaway.Typography.chargeTime).foregroundStyle(colors.text).frame(height: 20)
                    if layout.showsSecondLine { Text(time.quiet).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight).frame(height: 16) }
                }
                .lineLimit(1)
                .place(layout.time(isAtTop: reading.timeIsAtTop), alignment: .trailing)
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
                .place(plot)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([
            "Battery", reading.charge == nil ? "Charge not known" : "\(percent) charged", time.map { "\($0.strong) \($0.quiet)" }, ending(reading),
        ].compactMap { $0 }.joined(separator: ", "))
    }

    private func ending(_ reading: BatteryReading) -> String? {
        guard case .empties(let end) = reading.ahead else { return nil }
        return "empty \(clock(end))"
    }

    @ViewBuilder
    private func axis(_ reading: BatteryReading) -> some View {
        let layout = layout, plot = layout.plot, window = reading.window
        let moment = scrub.moment.map { Date(timeIntervalSince1970: $0) }.flatMap { $0 >= window.start && $0 <= window.end ? $0 : nil }
        let shown = moment.flatMap { moment in reading.charge(at: moment).map { (moment, $0) } }
        let isAhead = moment.map { $0 > reading.now } ?? false
        quiet(clock(window.start)).place(CGRect(x: 23, y: layout.axis, width: 80, height: 16), alignment: .leading)
        // Pointing at the forecast names its time, which then has the place of the end.
        if !isAhead {
            if case .empties(let end) = reading.ahead {
                // Never so far left that it meets the time beside it.
                quiet("empty \(clock(end))")
                    .place(CGRect(x: 21, y: layout.axis, width: min(plot.width, max(300, window.share(of: end) * plot.width + 26)), height: 16), alignment: .trailing)
            } else {
                quiet(clock(window.end)).place(CGRect(x: 289, y: layout.axis, width: 100, height: 16), alignment: .trailing)
            }
        }
        let share = window.share(of: moment ?? reading.now)
        let middle = min(300, max(58, share * plot.width))
        Text(label(reading, moment, shown?.1.percent)).cutaway(Cutaway.Typography.smallNumberStrong)
            .foregroundStyle(colors.text).fixedSize()
            .place(CGRect(x: 21 + middle - 100, y: layout.axis, width: 200, height: 16), alignment: .center)
        if let (moment, charge) = shown {
            ZStack(alignment: .topLeading) {
                Rectangle().fill(colors.text).place(CGRect(x: window.share(of: moment) * plot.width - 0.625, y: 0, width: 1.25, height: plot.height))
                ScrubDot(color: colors.text, edge: colors.solidCard, radius: 5)
                    .position(x: window.share(of: moment) * plot.width, y: layout.y(charge.line) - plot.minY)
            }
            .frame(width: plot.width, height: plot.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: layout.plotRadius))
            .place(plot)
        }
    }

    private func label(_ reading: BatteryReading, _ moment: Date?, _ percent: Double?) -> String {
        guard let moment else { return reading.charge.map { "Now, \(Int($0.rounded()))%" } ?? "Now" }
        guard let percent else { return "\(clock(moment)), not recorded" }
        return "\(clock(moment)), \(moment > reading.now ? "about " : "")\(Int(percent.rounded()))%"
    }

    private func quiet(_ text: String) -> some View {
        Text(text).cutaway(Cutaway.Typography.smallNumber).foregroundStyle(colors.secondTextOnLight).lineLimit(1).fixedSize()
    }
}

/// `PictureHeadline` for a live reading, 6 pt wider: the board's sentence misses its width by 2 pt, because rounded
/// digits are wider here than in Chrome. A clock with AM and PM gets the shorter line.
private struct BatteryHeadline: View {
    let number: String?
    let lines: (first: String, second: String?, short: String?)
    let colors: Cutaway.Colors

    var body: some View {
        HStack(alignment: .bottom, spacing: 15) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(number ?? "—").cutaway(Cutaway.Typography.mainNumber).foregroundStyle(colors.text)
                Text("W").cutaway(Cutaway.Typography.mainUnitSymbol).foregroundStyle(colors.secondTextOnLight)
            }
            .fixedSize()
            .frame(height: 62)
            .padding(.leading, -2)
            .offset(y: 6)
            ViewThatFits(in: .horizontal) {
                both(lines.second)
                if let short = lines.short { both(short) }
                both(nil)
            }
            .padding(.bottom, 3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([number.map { "Power, \($0) watts." }, lines.first, lines.second].compactMap { $0 }.joined(separator: " "))
        .place(CGRect(x: 22, y: 48, width: 384, height: 60), alignment: .bottomLeading)
    }

    private func both(_ second: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(lines.first).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 19)
            if let second { Text(second).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight).frame(height: 19) }
        }
        .lineLimit(1)
    }
}

// MARK: - Shared by Battery, Network and Disk

extension PictureStage {
    /// Whether there are readings to draw, old ones included.
    var showsReading: Bool { moment == .live || moment == .paused }
}

extension Cutaway.Typography.Style {
    /// Roughly how wide a text is, for the drawing around it.
    func width(of text: String) -> CGFloat {
        let weight: NSFont.Weight = self.weight == .regular ? .regular : self.weight == .medium ? .medium : .semibold
        var font = isTabular ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        if design == .rounded, let rounded = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: rounded, size: size) ?? font }
        return ((text as NSString).size(withAttributes: [.font: font]).width + tracking * CGFloat(text.count)).rounded(.up)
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

// MARK: - Gallery

#if DEBUG
extension GalleryText {
    /// A text where the picture puts it, as wide as it is.
    static func written(
        _ name: String, _ text: String?, _ style: Cutaway.Typography.Style, in rect: CGRect, _ alignment: HorizontalAlignment = .leading,
        color: KeyPath<CutawayPalette.Skin, iStatsCore.RGBColor> = \.text, isLarge: Bool = false
    ) -> GalleryText? {
        guard let text, !text.isEmpty else { return nil }
        let width = min(rect.width, style.width(of: text) + 3)
        let x = alignment == .leading ? rect.minX - 1 : alignment == .trailing ? rect.maxX - width + 1 : rect.midX - width / 2
        return GalleryText(name: name, rect: CGRect(x: x, y: rect.minY, width: width, height: rect.height), color: color, isLarge: isLarge)
    }
}

extension View {
    /// Behind a low picture, which does not fill the gallery. In the panel the frame draws this light.
    @ViewBuilder
    func onPanelLight(_ stage: PictureStage, cache: PictureCache) -> some View {
        if stage.scale < 1 {
            LayeredPicture(art: PanelLightArt(destination: stage.destination), size: PanelLightArt.size, ground: .clear, cache: cache) {
                self.frame(width: PanelLightArt.size.width, height: PanelLightArt.size.height, alignment: .topLeading)
            }
        } else { self }
    }
}

/// The readings of the boards, at 14:32. All of them are invented.
enum BoardMoment {
    static let zone = TimeZone(secondsFromGMT: 0) ?? .current
    static let now = Date(timeIntervalSince1970: 1_798_588_800 + 14 * 3600 + 32 * 60)
    static func hour(_ hour: Double) -> Date { now.addingTimeInterval((hour - 14 - 32.0 / 60) * 3600) }

    /// A half screen, as low as the frame makes a picture.
    @MainActor static func low(_ destination: PanelDestination, scale: CGFloat = StageLayout.smallScale) -> PictureStage {
        let full = PictureStage.full(destination)
        return PictureStage(
            destination: destination, height: (full.headline + (full.height - full.headline) * scale).rounded(), headline: full.headline, scale: scale)
    }
}

extension BatteryReading {
    enum Supply: CaseIterable { case alone, charging, helping, hold, unclear }

    /// A reading every five minutes on the curve of a board.
    private static func charges(_ points: [(Double, Double)]) -> [ChartPoint] {
        let segments = SmoothCurve.segments(points.map { .init(x: $0.0, y: $0.1) })
        return stride(from: points[0].0, to: points[points.count - 1].0, by: 1.0 / 12).compactMap { hour in
            LiveChartMath.yPosition(atX: hour, on: segments).map { ChartPoint(timestamp: BoardMoment.hour(hour).timeIntervalSince1970, value: $0) }
        }
    }

    static func board(_ name: String) -> BatteryReading {
        let time = 14 + 32.0 / 60, now = BoardMoment.now
        switch name {
        case "Charging":
            return BatteryReading(
                sample: PowerSample(hasBattery: true, charge: 56, state: .charging, currentMaxCapacity: 11_830, voltageVolts: 12,
                                    charger: ChargerReading(sizeWatts: 70, arrivingWatts: 66.2, macWatts: 14.2, batteryWatts: 52)),
                at: now, charges: charges([(7, 100), (8.5, 92), (10, 80), (11.5, 61), (13, 41), (13.9, 33.5), (14.1, 33), (14.3, 43), (time, 56)]),
                verdict: .strongEnough, cpuWatts: 6.3, gpuWatts: 4.6)
        case "Plugged":
            return BatteryReading(
                sample: PowerSample(hasBattery: true, charge: 100, state: .charged,
                                    charger: ChargerReading(sizeWatts: 65, arrivingWatts: 9.6, macWatts: 9.6, batteryWatts: 0)),
                at: now, charges: charges([(7, 88), (8.5, 79), (10, 70), (11, 64), (11.4, 63), (11.9, 78), (12.5, 91), (13.1, 98), (13.6, 100), (time, 100)]),
                verdict: .plenty(.full), cpuWatts: 3.4, gpuWatts: 1.9, fullSince: BoardMoment.hour(13.6))
        case "Weak":
            return BatteryReading(
                sample: PowerSample(hasBattery: true, charge: 58, state: .acConnected, currentMaxCapacity: 7_545, voltageVolts: 12,
                                    charger: ChargerReading(sizeWatts: 30, arrivingWatts: 29.1, macWatts: 41.3, batteryWatts: -12.2)),
                at: now, charges: charges([(7, 100), (8.5, 93), (10, 85), (11.5, 76), (12.6, 69), (13.3, 65), (13.6, 63), (14.1, 60), (time, 58)]),
                verdict: .tooWeak, cpuWatts: 26.1, gpuWatts: 8.4)
        default:
            return BatteryReading(
                sample: PowerSample(hasBattery: true, charge: 78, state: .discharging, powerDrawWatts: 14.2), at: now,
                charges: charges([(7, 62), (8.2, 80), (9.2, 96), (9.8, 100), (10.6, 100), (11.4, 95), (12.2, 91), (13, 88), (13.6, 84), (14.2, 80), (time, 78)]),
                forecast: BatteryForecast(energyWattHours: 70.6, drawWatts: 14.2, chargePercent: 78, date: now),
                cpuWatts: 6.3, gpuWatts: 4.6, unpluggedAt: BoardMoment.hour(10.6))
        }
    }

    /// Any charge with any supply, level for the last five hours.
    static func level(_ charge: Double?, _ supply: Supply) -> BatteryReading {
        let now = BoardMoment.now
        let charger: ChargerReading? = switch supply {
        case .alone: nil
        case .charging: ChargerReading(sizeWatts: 70, arrivingWatts: 66.2, macWatts: 14.2, batteryWatts: 52)
        case .helping: ChargerReading(sizeWatts: 30, arrivingWatts: 29.1, macWatts: 41.3, batteryWatts: -12.2)
        case .hold: ChargerReading(sizeWatts: 65, arrivingWatts: 9.6, macWatts: 9.6, batteryWatts: 0)
        // More goes out than comes in.
        case .unclear: ChargerReading(sizeWatts: 65, arrivingWatts: 20, macWatts: 50, batteryWatts: 30)
        }
        let state: BatteryState = switch supply { case .alone: .discharging; case .charging: .charging; default: .acConnected }
        let before = charge.map { charge in (0..<60).map { ChartPoint(timestamp: now.timeIntervalSince1970 - Double(60 - $0) * 300, value: charge) } } ?? []
        return BatteryReading(
            sample: PowerSample(hasBattery: true, charge: charge, state: state, currentMaxCapacity: 6000,
                                powerDrawWatts: supply == .alone ? 14.2 : nil, voltageVolts: 12, charger: charger),
            at: now, charges: before,
            forecast: supply == .alone ? charge.flatMap { BatteryForecast(energyWattHours: 0.7 * $0, drawWatts: 14.2, chargePercent: $0, date: now) } : nil,
            cpuWatts: 6.3, gpuWatts: 4.6)
    }
}

extension GalleryPart {
    static let battery: GalleryPart = {
        let full = PictureStage.full(BatteryArt.destination)
        var paused = full, missing = full, first = full
        paused.moment = .paused
        missing.moment = .missing("No battery reading. macOS is not reporting it right now.")
        first.moment = .first
        return GalleryPart(
            name: "battery", destination: BatteryArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                batteryCase("board", .board(""), full), batteryCase("charging", .board("Charging"), full, "A-Battery-Charging"),
                batteryCase("plugged", .board("Plugged"), full, "A-Battery-Plugged"), batteryCase("weak", .board("Weak"), full, "A-Battery-Weak"),
                batteryCase("0", .level(0, .alone), full), batteryCase("50", .level(50, .alone), full), batteryCase("100", .level(100, .alone), full),
                batteryCase("charging-0", .level(0, .charging), full), batteryCase("helping-50", .level(50, .helping), full),
                batteryCase("hold-50", .level(50, .hold), full), batteryCase("hold-80", .level(80, .hold), full),
                batteryCase("unclear", .level(56, .unclear), full), batteryCase("no-charge", .level(nil, .alone), full),
                batteryCase("paused", .board(""), paused), batteryCase("missing", nil, missing), batteryCase("first", nil, first),
                batteryCase("low", .board(""), BoardMoment.low(BatteryArt.destination)),
                batteryCase("low-60", .board("Charging"), BoardMoment.low(BatteryArt.destination, scale: 0.6)),
            ])
    }()

    private static func batteryCase(_ name: String, _ reading: BatteryReading?, _ stage: PictureStage, _ board: String = "A-Battery") -> GalleryCase {
        let art = BatteryArt(stage: stage), layout = BatteryLayout(stage), shown = BatteryFlow.Shown(reading, stage: stage)
        return GalleryCase(
            name: name, board: board,
            picture: {
                AnyView(BatteryPicture(reading: reading, stage: stage, scrub: .constant(ScrubModel()), cache: $0)
                    .environment(\.locale, Locale(identifier: "es_ES")).environment(\.timeZone, BoardMoment.zone).onPanelLight(stage, cache: $0))
            },
            ground: {
                art.drawBack($0)
                BatteryFlow.draw(shown, with: $0)
            },
            fixed: art.drawBack,
            places: BatteryFlow.betweenCards(layout) + [layout.icon(in: layout.charger), layout.bar(in: layout.charger), layout.bar(in: layout.mac), layout.plot],
            texts: batteryTexts(reading, stage, layout))
    }

    private static func batteryTexts(_ reading: BatteryReading?, _ stage: PictureStage, _ layout: BatteryLayout) -> [GalleryText] {
        typealias Style = Cutaway.Typography
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "es_ES"))
        style.timeZone = BoardMoment.zone
        func clock(_ date: Date) -> String { date.formatted(style) }
        func axis(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x, y: layout.axis, width: width, height: 16) }
        // The sentence ends 6 pt further right than in the other pictures.
        var texts = GalleryText.headline(hasReading: reading != nil && stage.moment == .live).map {
            GalleryText(name: $0.name, rect: $0.name == "number" ? $0.rect : CGRect(x: 82, y: $0.rect.minY, width: 324, height: 19), color: $0.color, isLarge: $0.isLarge)
        }
        func node(_ card: CGRect, _ name: String, _ detail: String?) {
            let words = layout.words(in: card), (top, bottom) = words.divided(atDistance: 17, from: .minYEdge)
            texts += [
                .written("card name", name, Style.bodyStrong, in: top),
                .written("card detail", detail, Style.smallNumber, in: bottom, color: \.secondTextOnLight),
            ].compactMap { $0 }
        }
        node(layout.charger, reading?.chargerName ?? "Charger", reading?.chargerDetails(clock: clock).first ?? "—")
        node(layout.mac, "This Mac", reading?.macWatts.map { BatteryReading.watts($0) + " in use" } ?? "Not known")
        guard let reading else { return texts }
        texts += [.written("watts from the charger", reading.chargerWatts, Style.bodyStrong, in: layout.linkWatts, .center)].compactMap { $0 }
        if !layout.isCompact {
            switch reading.flow {
            case .charging: texts += [.written("battery line", reading.batteryText, Style.bodyStrong, in: CGRect(x: 110, y: 207, width: 200, height: 16))].compactMap { $0 }
            case .onBattery, .helping: texts += [.written("battery line", reading.batteryText, Style.bodyStrong, in: CGRect(x: 112, y: 207, width: 200, height: 16), .trailing)].compactMap { $0 }
            case .resting, .unclear:
                texts += [.written("battery line", reading.batteryText, Style.small, in: CGRect(x: 22, y: 207, width: 200, height: 16), color: \.secondTextOnLight)].compactMap { $0 }
            }
        }
        let percent = reading.charge.map { "\(Int($0.rounded()))%" } ?? "—"
        texts += [.written("charge", percent, Style.chargeNumber, in: layout.percent, isLarge: true)].compactMap { $0 }
        if let time = reading.timeLeft(clock: clock) {
            let (top, bottom) = layout.time(isAtTop: reading.timeIsAtTop).divided(atDistance: 20, from: .minYEdge)
            texts += [.written("time left", time.strong, Style.chargeTime, in: top, .trailing)].compactMap { $0 }
            if layout.showsSecondLine { texts += [.written("time left, second line", time.quiet, Style.small, in: bottom, .trailing, color: \.secondTextOnLight)].compactMap { $0 } }
        }
        // The axis lies on the light below the shell.
        texts += [
            .init(name: "start", rect: axis(22, 60), color: \.secondTextOnLight),
            .written("now", reading.charge == nil ? "Now" : "Now, \(percent)", Style.smallNumberStrong, in: axis(21 + reading.window.share(of: reading.now) * layout.plot.width - 100, 200), .center),
        ].compactMap { $0 }
        texts.append(.init(name: "end", rect: axis(240, 156), color: \.secondTextOnLight))
        return texts
    }
}
#endif
