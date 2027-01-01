import SwiftUI
import iStatsCore

/// The Overview picture: the opened Mac, whose parts carry their own readings. Measures are those of the boards `Main`,
/// `Main-Air`, `-Mini`, `-Studio` and `-iMac`; the words on the parts are in `OverviewContent.swift`.
///
/// The case, the fans and the coloured parts are kept. Every part has a small live layer of its own, so a new
/// reading draws one part and nothing else.
struct OverviewArt: PictureArt {
    static let destination = PanelDestination.overview

    let places: OverviewPlaces
    /// Turned off in Settings: they lose their colour.
    var off: Set<MetricCategory> = []
    var isPaused = false

    var id: String {
        "overview-\(places.id)-\(off.map(\.rawValue).sorted().joined(separator: ","))-\(isPaused)"
    }

    func drawBack(_ painter: Painter) {
        let map = places.map, finish = CutawayPalette.OpenedCase(dark: painter.isDark)
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        if let stand = map.stand?.cgPath(y: places.y) {
            painter.fill(stand, finish.stand)
            painter.stroke(stand, finish.standEdge, width: 1)
        }
        for port in map.ports { painter.fill(Painter.rounded(port, 3), finish.port) }
        painter.card(places.outline, radius: places.outlineRadius, of: Self.destination)
        if let camera = map.camera { painter.fill(CGPath(ellipseIn: camera, transform: nil), finish.port) }
        if let hinge = map.hinge {
            painter.within(CGPath(rect: hinge, transform: nil)) {
                painter.fill(Painter.rounded(CGRect(x: hinge.minX, y: hinge.minY - 8, width: hinge.width, height: hinge.height + 8), 4), finish.hinge)
            }
        }

        if let pipe = map.heatPipe, let area = map.heatPipeArea(fanCount: places.fanCount) {
            painter.faint(if: off.contains(.fan)) {
                painter.within(CGPath(rect: area, transform: nil)) {
                    painter.dimmed(if: isPaused) { painter.stroke(pipe.path.cgPath(y: places.y), tone(finish.heatPipe), width: pipe.width, cap: .round) }
                }
            }
        }
        for fan in places.fans {
            painter.faint(if: off.contains(.fan)) {
                painter.dimmed(if: isPaused) { painter.openedFan(fan, finish: finish, tone: tone) }
                painter.raisedDisc(
                    at: fan.center, radius: fan.discRadius, color: tone(finish.fanNumber), shadow: finish.fanNumberShadow, drop: 3, blur: 10, inset: 2)
            }
        }
        for speaker in map.speakers { painter.grille(places.rect(speaker), tone(finish.speaker)) }

        // As in the boards, from back to front.
        for category in [MetricCategory.network, .cpu, .gpu, .memory, .thermal, .disk, .power] {
            guard let pane = places.pane(category) else { continue }
            let isOff = off.contains(category)
            painter.faint(if: isOff) {
                painter.tintedPart(pane.rect, radius: pane.radius, tint: .init(tone(CutawayPalette.OpenedPart(category, dark: painter.isDark).tile), dark: painter.isDark))
            }
            guard category == .thermal, !isOff else { continue }
            let bar = places.heatScale
            painter.fill(
                Painter.rounded(bar, 3), CutawayPalette.heatScale(dark: painter.isDark).map { ($0.position, tone($0.color)) },
                from: CGPoint(x: bar.minX, y: 0), to: CGPoint(x: bar.maxX, y: 0))
        }
    }

    private func tone(_ color: iStatsCore.RGBColor) -> iStatsCore.RGBColor {
        isPaused ? color.saturated(by: CutawayPalette.pausedCardSaturation) : color
    }
}

extension Painter {
    /// A part that is turned off or not watched.
    func faint(if isOff: Bool, _ draw: () -> Void) {
        guard isOff else { return draw() }
        context.saveGState()
        context.setAlpha(CutawayPalette.unwatchedOpacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// A ring for the speed around a clear well with swept blades (`fan` in `art.js`). The blades stand still.
    /// - Parameter hasTrack: The Settings map shows no speed, so its fans have no ring.
    func openedFan(
        _ fan: OverviewPlaces.Fan, finish: CutawayPalette.OpenedCase, hasTrack: Bool = true, tone: (iStatsCore.RGBColor) -> iStatsCore.RGBColor = { $0 }
    ) {
        let wheel = fan.wheelRadius, count = fan.radius > 40 ? 15 : 13, hub = wheel * 0.3
        func circle(_ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }
        context.saveGState()
        context.translateBy(x: fan.center.x, y: fan.center.y)
        if hasTrack { stroke(OverviewPlaces.Fan.arc(center: .zero, radius: fan.radius, share: 1), tone(finish.fanTrack), width: 3, cap: .round) }
        fill(circle(wheel), finish.fanWell)
        let blade = Self.blade(radius: wheel, count: count, rim: 1.5), stops = finish.blade.map { (position: $0.position, color: tone($0.color)) }
        for _ in 0..<count {
            fill(blade, stops, across: blade.boundingBoxOfPath, from: .zero, to: CGPoint(x: 1, y: 1))
            context.rotate(by: 2 * .pi / CGFloat(count))
        }
        fill(circle(hub), tone(finish.fanHub))
        stroke(circle(hub - 0.4), tone(finish.fanHubEdge), width: 0.8)
        context.restoreGState()
    }

    /// One dot every 6 points.
    func grille(_ rect: CGRect, _ color: iStatsCore.RGBColor) {
        let dots = CGMutablePath()
        for y in stride(from: rect.minY + 3, to: rect.maxY, by: 6) {
            for x in stride(from: rect.minX + 3, to: rect.maxX, by: 6) { dots.addEllipse(in: CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)) }
        }
        within(CGPath(rect: rect, transform: nil)) { fill(dots, color) }
    }
}

extension DrawingPath {
    /// The path with other heights, for a low screen.
    func cgPath(y: (CGFloat) -> CGFloat) -> CGPath {
        let path = CGMutablePath()
        func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: y(point.y)) }
        for step in steps {
            switch step {
            case .move(let point): path.move(to: place(point))
            case .line(let point): path.addLine(to: place(point))
            case .curve(let point, let control1, let control2):
                path.addCurve(to: place(point), control1: place(control1), control2: place(control2))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

// MARK: - Places

/// Where everything is on this Mac and this screen.
///
/// On a low screen the parts keep their width and their order. They do not all shrink alike: a part that is one line
/// high already gives up less than a tall one, so that every name and number can stay.
struct OverviewPlaces: Hashable, Sendable {
    struct Pane: Hashable, Sendable {
        let rect: CGRect
        let radius: CGFloat
        var path: CGPath { Painter.rounded(rect, radius) }
    }

    struct Fan: Hashable, Sendable {
        let center: CGPoint
        let radius: CGFloat
        /// Always with the wide rim of the boards.
        var isOnMap = false
        /// Behind the number.
        var discRadius: CGFloat { radius >= 36 ? 23 : 15.5 }
        /// Of the blades. A small fan gives them more of its room, so that they can still be seen around the number.
        var wheelRadius: CGFloat { radius - (radius >= 36 || isOnMap ? 7.5 : 5) }
        var frame: CGRect { CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius) }

        /// From the lower left over the top to the lower right.
        static func arc(center: CGPoint, radius: CGFloat, share: Double) -> CGPath {
            let path = CGMutablePath(), start = 0.75 * CGFloat.pi
            path.addArc(center: center, radius: radius - 2, startAngle: start, endAngle: start + 1.5 * .pi * min(1, max(0, share)), clockwise: false)
            return path
        }
    }

    /// The drawn family, never `macPro` or `unknown`.
    let family: MachineFamily
    let hasBattery: Bool
    /// The fans this Mac has, if known. Places without one stay empty.
    let fanCount: Int?
    let height: CGFloat
    let map: MachineMap
    /// 1 as on the board, 0 on the lowest screen.
    private let room: CGFloat

    init(_ family: MachineFamily, hasBattery: Bool, fanCount: Int? = nil, stage: PictureStage) {
        self.family = family.drawn(hasBattery: hasBattery)
        self.hasBattery = hasBattery
        self.fanCount = fanCount
        height = stage.height
        map = .overview(family, hasBattery: hasBattery)
        room = min(1, max(0, (stage.scale - 0.5) / 0.5))
    }

    static func == (a: OverviewPlaces, b: OverviewPlaces) -> Bool {
        a.family == b.family && a.hasBattery == b.hasBattery && a.fanCount == b.fanCount && a.height == b.height && a.room == b.room
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(family)
        hasher.combine(fanCount)
        hasher.combine(height)
    }

    var id: String { "\(family.rawValue)-\(hasBattery)-\(fanCount.map(String.init) ?? "all")-\(height)" }

    /// Heights on the board, and the same places on a screen of half the height.
    private var steps: [(board: CGFloat, low: CGFloat)] {
        switch family {
        case .macBookAir: return [(46, 46), (60, 54), (120, 88), (128, 94), (270, 166), (280, 172), (424, 230), (438, 238)]
        case .macMini: return [(46, 46), (62, 50), (92, 56), (168, 106), (182, 112), (282, 166), (290, 172), (424, 230), (438, 238)]
        case .macStudio:
            return [(46, 46), (62, 51), (66, 53), (148, 101), (184, 105), (276, 149), (284, 153), (321, 180), (330, 184), (424, 232), (438, 238)]
        case .iMac:
            return [(46, 46), (62, 53), (120, 86), (128, 90), (222, 137), (230, 141), (310, 177), (316, 181), (404, 226), (412, 231), (441, 243)]
        default: return [(46, 46), (60, 54), (120, 88), (127, 93), (227, 137), (234, 142), (271, 170), (280, 176), (424, 230), (438, 238)]
        }
    }

    var isLow: Bool { room < 1 }

    /// A height on the board, on this screen.
    func y(_ board: CGFloat) -> CGFloat {
        let steps = steps
        guard room < 1, board > steps[0].board else { return board }
        var low = board - steps[steps.count - 1].board + steps[steps.count - 1].low
        for (above, below) in zip(steps, steps.dropFirst()) where board <= below.board {
            low = above.low + (board - above.board) / (below.board - above.board) * (below.low - above.low)
            break
        }
        return low + (board - low) * room
    }

    func rect(_ board: CGRect) -> CGRect {
        let top = y(board.minY).rounded()
        return CGRect(x: board.minX, y: top, width: board.width, height: y(board.maxY).rounded() - top)
    }

    var outline: CGRect { rect(map.outline.frame) }
    var outlineRadius: CGFloat {
        let radius = map.outline.radius
        return max(min(radius, 28), radius * outline.height / map.outline.frame.height)
    }

    func pane(_ category: MetricCategory) -> Pane? {
        map.part(category).map { part in
            let rect = rect(part.pane.frame)
            return Pane(rect: rect, radius: min(part.pane.radius, rect.height / 2))
        }
    }

    var fans: [Fan] {
        // On a low screen a fan takes all the height between its neighbours. The Air has none.
        let low: (middle: CGFloat, radius: CGFloat)
        switch family {
        case .macMini: low = (79, 28)
        case .macStudio: low = (76, 25)
        case .iMac: low = (204, 24)
        default: low = (82, 30)
        }
        return map.fans.prefix(max(0, fanCount ?? map.fans.count)).map { fan in
            let middle = low.middle + (fan.center.y - low.middle) * room, radius = low.radius + (fan.radius - low.radius) * room
            return Fan(center: CGPoint(x: fan.center.x, y: middle.rounded()), radius: radius.rounded())
        }
    }

    // MARK: The hottest part

    enum HeatShape { case line, narrow, wide }

    var heatShape: HeatShape {
        guard let pane = pane(.thermal)?.rect else { return .line }
        return pane.width < 120 ? .narrow : pane.height < 52 ? .line : .wide
    }

    var heatScale: CGRect {
        let pane = pane(.thermal)?.rect ?? .zero
        let below: CGFloat = heatShape == .line && pane.height < 37 ? 5 : heatShape == .wide ? 13 : pane.height < 60 && heatShape == .narrow ? 6 : 9
        return CGRect(x: pane.minX + 11, y: pane.maxY - below - 5, width: pane.width - 22, height: 5)
    }

    /// 20° on the left, 105° on the right.
    func heatMarker(celsius: Double) -> CGPoint {
        let bar = heatScale
        return CGPoint(x: bar.minX + min(1, max(0, (celsius - 20) / 85)) * bar.width + 0.5, y: bar.midY)
    }
}

// MARK: - Live layer

/// What a reading draws on one part. Equal ones draw nothing.
struct OverviewLive: Hashable {
    enum Drawing: Equatable {
        case nothing
        /// The last minute, `x` from 0 to 1 and the height from 0 to 1 of `height`. `clear` is the lowest line of
        /// small text: a wave that rises above it gets weaker in dark mode, so that the text stays readable.
        case wave([LiveChartMath.Point2D], height: CGFloat, clear: CGFloat = .infinity)
        case level(Double)
        case hottest(CGPoint)
        case speed(share: Double)
        case charge(CalmCurve, now: Date, percent: Double, ChargeAhead)
        case watts([OverviewWatts.Bar])
    }

    let category: MetricCategory
    let pane: OverviewPlaces.Pane
    let drawing: Drawing
    let hasLamp: Bool
    let isPaused: Bool
    let isFront: Bool
    let isLow: Bool

    func hash(into hasher: inout Hasher) {
        hasher.combine(category)
        hasher.combine(pane)
        hasher.combine(hasLamp)
        hasher.combine(isPaused)
    }

    private func tone(_ color: iStatsCore.RGBColor) -> iStatsCore.RGBColor {
        isPaused ? color.saturated(by: CutawayPalette.pausedCardSaturation) : color
    }

    private func tone(_ stops: [Painter.Stop]) -> [Painter.Stop] { stops.map { ($0.position, tone($0.color)) } }

    func draw(with painter: Painter) {
        let finish = CutawayPalette.OpenedPart(category, dark: painter.isDark, isFront: isFront, isFaint: isLow), rect = pane.rect
        switch drawing {
        case .nothing: break
        case .wave(let points, let height, let clear):
            painter.within(pane.path) {
                painter.dimmed(if: isPaused) {
                    guard let first = points.first, let last = points.last, points.count > 1 else { return }
                    func place(_ point: LiveChartMath.Point2D) -> CGPoint {
                        CGPoint(x: rect.minX + point.x * rect.width, y: rect.maxY - min(1, max(0, point.y)) * height)
                    }
                    let path = CGMutablePath()
                    path.addCurve(through: points.map(place))
                    path.addLine(to: CGPoint(x: place(last).x, y: rect.maxY))
                    path.addLine(to: CGPoint(x: place(first).x, y: rect.maxY))
                    path.closeSubpath()
                    let above = min(1, max(0, clear - path.boundingBoxOfPath.minY) / 14), strength = painter.isDark ? 1 - 0.7 * above : 1
                    painter.fillDown(path, tone(category == .network ? finish.traffic : finish.wave).map { ($0.position, $0.color.withAlpha($0.color.alpha * strength)) })
                }
            }
        case .level(let share):
            let height = min(1, max(0, share)) * rect.height
            guard height > 0 else { break }
            painter.within(pane.path) {
                painter.dimmed(if: isPaused) {
                    let full = CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height)
                    let isBehindName = height > rect.height - 24
                    let level = isBehindName ? CutawayPalette.OpenedPart(category, dark: painter.isDark, isFaint: true).level : finish.level
                    painter.fillDown(CGPath(rect: full, transform: nil), tone(level))
                    // In a low part the edge would run through the name.
                    guard rect.height >= 60 || rect.height - height > 20 else { return }
                    painter.cell(CGRect(x: full.minX, y: full.minY, width: full.width, height: min(1, height)), radius: 0, color: finish.levelEdge)
                }
            }
        case .hottest(let center):
            painter.within(pane.path) {
                painter.raisedDisc(
                    at: center, radius: 5.5, color: CutawayPalette.heatMarker, shadow: CutawayPalette.hottestShadow, drop: 1, blur: 4, inset: 0)
            }
        case .speed(let share):
            guard share > 0 else { break }
            let color = tone(CutawayPalette.OpenedCase(dark: painter.isDark).fan)
            painter.dimmed(if: isPaused) {
                painter.stroke(
                    OverviewPlaces.Fan.arc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2, share: share), color, width: 3, cap: .round)
            }
        case .charge(let curve, let now, let percent, let ahead):
            painter.within(pane.path) {
                painter.dimmed(if: isPaused) { drawCharge(curve, now, percent, ahead, finish, painter) }
            }
        case .watts(let bars):
            for (index, bar) in bars.enumerated() {
                let ends = isLow ? bar.rect.height / 2 : max(8, pane.radius - 14)
                let left = index == 0 ? ends : 8, right = index == bars.count - 1 ? ends : 8
                let path = Painter.rounded(bar.rect, topLeft: left, topRight: right, bottomRight: right, bottomLeft: left)
                painter.fill(path, tone(finish.watts[bar.kind.index]))
                painter.within(path) {
                    var down = CGAffineTransform(translationX: 0, y: 1)
                    painter.ring(CGPath(rect: bar.rect, transform: nil), inside: path.copy(using: &down) ?? path, color: finish.wattsEdge)
                }
            }
        }
        if hasLamp { drawLamp(painter) }
    }

    private func drawLamp(_ painter: Painter) {
        let center = lampCenter
        func circle(_ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }
        painter.ring(circle(6.5), inside: circle(4.5), color: CutawayPalette.partLampRing(dark: painter.isDark))
        painter.fill(circle(4.5), tone(CutawayPalette.partLamp))
    }

    /// In the upper right corner of a part, and on the ring of a fan.
    var lampCenter: CGPoint {
        let rect = pane.rect
        if category == .fan {
            let reach = (rect.width / 2 - 6.5) * 0.7071
            return CGPoint(x: rect.midX + reach, y: rect.midY - reach)
        }
        return CGPoint(x: rect.maxX - 15.5, y: rect.minY + (rect.height < 72 ? min(12, max(9.5, rect.height * 0.25)) : 16.5))
    }

    // MARK: Charge

    /// The board shows 14 of the 16.5 hours of the Battery panel, from the same start.
    private static let shownHours = 14.0

    private func drawCharge(_ curve: CalmCurve, _ now: Date, _ percent: Double, _ ahead: ChargeAhead, _ finish: CutawayPalette.OpenedPart, _ painter: Painter) {
        let rect = pane.rect, window = ChargeWindow(now: now), isLow = rect.height < 100
        // On a low screen all words are in one line above the curve, and the marker is smaller.
        // A line that runs at the very top keeps clear of the words.
        let isHigh: Bool
        switch ahead {
        case .stays: isHigh = percent > 90
        case .fills: isHigh = true
        case .empties, .unknown: isHigh = false
        }
        let top = rect.minY + (isLow ? 37 : rect.height / 3 + (isHigh ? 8 : 0))
        func place(_ share: Double, _ charge: Double) -> CGPoint {
            CGPoint(x: rect.minX + share * ChargeWindow.hours / Self.shownHours * rect.width, y: top + (100 - charge) / 100 * (rect.maxY - top))
        }
        func filled(_ line: CGPath, from start: CGFloat) -> CGPath {
            let area = line.mutableCopy() ?? CGMutablePath()
            area.addLine(to: CGPoint(x: area.currentPoint.x, y: rect.maxY))
            area.addLine(to: CGPoint(x: start, y: rect.maxY))
            area.closeSubpath()
            return area
        }
        let marker = place(window.share(of: now), percent)
        let runs = curve.runs.filter { $0.count > 1 }.map { run -> (CGPath, CGFloat) in
            let points = run.map { place($0.x, $0.y) }, path = CGMutablePath()
            path.addCurve(through: points)
            return (path, points[0].x)
        }
        for (line, start) in runs { painter.fillDown(filled(line, from: start), tone(CutawayPalette.partCharge(dark: painter.isDark))) }

        let next = CGMutablePath()
        next.move(to: marker)
        switch ahead {
        case .unknown: break
        case .stays: next.addLine(to: CGPoint(x: rect.maxX, y: marker.y))
        case .empties(let end): next.addLine(to: CGPoint(x: max(marker.x + 1, place(window.share(of: end), 0).x), y: rect.maxY))
        case .fills:
            guard let bend = ahead.bend(now: now, charge: percent, in: window) else { break }
            next.addCurve(to: place(bend.end.x, bend.end.y), control1: place(bend.control1.x, bend.control1.y), control2: place(bend.control2.x, bend.control2.y))
            if next.currentPoint.x < rect.maxX { next.addLine(to: CGPoint(x: rect.maxX, y: next.currentPoint.y)) }
        }
        if ahead != .unknown {
            painter.fillDown(filled(next, from: marker.x), tone(CutawayPalette.partForecast(dark: painter.isDark)))
            painter.stroke(next, tone(finish.tile), width: 2, dash: [1, 6], cap: .round)
        }
        for (line, _) in runs { painter.stroke(line, tone(CutawayPalette.chargeLine(dark: painter.isDark)), width: 2) }

        func circle(_ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: marker.x - radius, y: marker.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }
        painter.fill(circle(isLow ? 8 : 12), CutawayPalette.partChargeHalo)
        painter.fill(circle(isLow ? 4.5 : 6), PaletteContrast.white)
        painter.stroke(circle(isLow ? 4.5 : 6), tone(CutawayPalette.chargeMarkerRing(dark: painter.isDark)), width: 2)
    }
}

/// The watts of a Mac without a battery as three bars, each as wide as its share.
enum OverviewWatts {
    struct Bar: Equatable {
        let kind: PowerShares.Segment.Kind
        let rect: CGRect
        let watts: Double
    }

    /// Like `flex` in the drawing: shares of the room, but none narrower than its words. What one gains the others lose.
    /// - Parameter padding: Of each bar, left and right together. Only what is left of the room is shared out.
    static func widths(_ watts: [Double], least: [CGFloat], padding: [CGFloat], room: CGFloat) -> [CGFloat] {
        var fixed: Set<Int> = []
        while true {
            let free = watts.indices.reduce(room) { $0 - (fixed.contains($1) ? least[$1] : padding[$1]) }
            let sum = watts.indices.filter { !fixed.contains($0) }.reduce(0) { $0 + max(0, watts[$1]) }
            func width(_ index: Int) -> CGFloat {
                fixed.contains(index) ? least[index] : sum > 0 ? padding[index] + free * max(0, watts[index]) / sum : least[index]
            }
            let tight = watts.indices.filter { !fixed.contains($0) && width($0) < least[$0] }
            guard !tight.isEmpty else { return watts.indices.map(width) }
            fixed.formUnion(tight)
        }
    }
}

extension PowerShares.Segment.Kind {
    var index: Int {
        switch self {
        case .cpu: return 0
        case .gpu: return 1
        case .rest: return 2
        }
    }
}

// MARK: - Picture

struct OverviewPicture: View {
    /// Nil until the first reading.
    let reading: OverviewReading?
    /// From `MachineFamily` and `latestPower`.
    let family: MachineFamily
    let hasBattery: Bool
    /// The fans this Mac has, if known.
    var fanCount: Int?
    var stage = PictureStage.full(OverviewArt.destination)
    var cache: PictureCache = .shared
    /// The part that was clicked, with its place.
    var openFrom: (MetricCategory, PanelMove.Part) -> Void = { _, _ in }

    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let content = OverviewContent(
            reading: reading, places: OverviewPlaces(family, hasBattery: hasBattery, fanCount: fanCount, stage: stage), moment: stage.moment, clock: clock)
        let items = content.items.inReadingOrder(\.pane.rect)
        LayeredPicture(art: content.art, size: stage.size, ground: Cutaway.colors(for: OverviewArt.destination).base, cache: cache) {
            ZStack(alignment: .topLeading) {
                if stage.showsDrawing {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        OverviewPartButton(item: item) { openFrom(item.category, .init(rect: item.pane.rect, radius: item.pane.radius)) }
                            .equatable()
                            .place(item.pane.rect)
                            .accessibilitySortPriority(Double(items.count - index))
                    }
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Parts of your Mac")
        }
    }

    private func clock(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }
}

/// One part with its reading. SwiftUI looks at it again only when its own reading is different.
private struct OverviewPartButton: View, Equatable {
    let item: OverviewContent.Item
    let open: () -> Void

    nonisolated static func == (a: OverviewPartButton, b: OverviewPartButton) -> Bool { a.item == b.item }

    var body: some View {
        let rect = item.pane.rect
        Button(action: open) {
            ZStack(alignment: .topLeading) {
                PictureLiveLayer(reading: item.live, area: rect) { $0.draw(with: $1) }
                ForEach(item.texts, id: \.name) { text in
                    Text(text.text).cutaway(text.style).foregroundStyle(Cutaway.color(light: item.inks[0], dark: item.inks[1])).lineLimit(1)
                        .place(text.rect.offsetBy(dx: -rect.minX, dy: -rect.minY), alignment: text.alignment)
                }
            }
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            .contentShape(RoundedRectangle(cornerRadius: item.pane.radius, style: .circular))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }
}
