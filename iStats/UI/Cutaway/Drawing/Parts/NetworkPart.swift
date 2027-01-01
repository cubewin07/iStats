import SwiftUI
import iStatsCore

/// The Network picture: down and up over five minutes on one scale, and the way from this Mac to the internet.
/// Measures are those of the board `A-Network`.
struct NetworkArt: PictureArt {
    static let destination = PanelDestination.category(.network)
    let layout: NetworkLayout

    let id = "network"

    init(stage: PictureStage) { layout = NetworkLayout(stage) }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        for (place, draw) in zip([19.0, 181, 343], [Self.drawLaptop, Self.drawRouter, Self.drawGlobe]) {
            painter.context.saveGState()
            painter.context.translateBy(x: place, y: layout.objects)
            draw(painter)
            painter.context.restoreGState()
        }
    }

    private typealias Colors = CutawayPalette.RouteObject

    private static func ellipse(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), transform: nil)
    }

    /// `obj.mac` in `art.js`.
    private static func drawLaptop(_ painter: Painter) {
        painter.fill(ellipse(29, 36.5, 26, 2.5), Colors.shadow)
        painter.fill(Painter.rounded(CGRect(x: 9.5, y: 3.5, width: 39, height: 27), 3), Colors.laptopFrame)
        let screen = CGRect(x: 11.2, y: 5.2, width: 35.6, height: 23)
        let glass = Painter.rounded(screen, 1.6)
        // From corner to corner of a shape that is not square: the gradient runs across it, not at 45 degrees.
        painter.within(glass) {
            painter.context.translateBy(x: screen.minX, y: screen.minY)
            painter.context.scaleBy(x: screen.width, y: screen.height)
            painter.fill(CGPath(rect: CGRect(x: 0, y: 0, width: 1, height: 1), transform: nil), Colors.laptopScreen, from: .zero, to: CGPoint(x: 1, y: 1))
        }
        let sheen = CGMutablePath()
        sheen.move(to: CGPoint(x: 11.2, y: 21))
        sheen.addCurve(to: CGPoint(x: 46.8, y: 12), control1: CGPoint(x: 20, y: 13), control2: CGPoint(x: 28, y: 25))
        sheen.addLine(to: CGPoint(x: 46.8, y: 28.2))
        sheen.addLine(to: CGPoint(x: 11.2, y: 28.2))
        sheen.closeSubpath()
        painter.within(glass) { painter.fill(sheen, Colors.laptopSheen) }
        painter.fill(Painter.rounded(CGRect(x: 26.5, y: 5, width: 5, height: 2.3), topLeft: 0, topRight: 0, bottomRight: 0.8, bottomLeft: 0.8), Colors.laptopFrame)
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 4, y: 31))
        body.addLine(to: CGPoint(x: 54, y: 31))
        body.addLine(to: CGPoint(x: 52.5, y: 34.2))
        body.addQuadCurve(to: CGPoint(x: 50.7, y: 35.3), control: CGPoint(x: 52, y: 35.3))
        body.addLine(to: CGPoint(x: 7.3, y: 35.3))
        body.addQuadCurve(to: CGPoint(x: 5.5, y: 34.2), control: CGPoint(x: 6, y: 35.3))
        body.closeSubpath()
        painter.fillDown(body, Colors.laptopBody)
        painter.stroke(line((4, 31), (54, 31)), Colors.edge, width: 0.8)
        painter.fill(Painter.rounded(CGRect(x: 24, y: 31, width: 10, height: 1.6), topLeft: 0, topRight: 0, bottomRight: 0.8, bottomLeft: 0.8), Colors.laptopNotch)
    }

    /// `obj.router` in `art.js`.
    private static func drawRouter(_ painter: Painter) {
        painter.fill(ellipse(29, 36.5, 18, 2), Colors.shadow)
        painter.fillDown(Painter.rounded(CGRect(x: 13, y: 21, width: 32, height: 14), 5), Colors.routerBody)
        painter.stroke(Painter.rounded(CGRect(x: 13.3, y: 21.3, width: 31.4, height: 13.4), 4.7), Colors.edge, width: 0.6)
        painter.fill(ellipse(29, 28, 1.7, 1.7), Colors.routerLamp)
        // Arcs through two points at one height, like `a12 12 0 0 1 17 0`.
        for (left, y, width, radius) in [(20.5, 13.5, 17.0, 12.0), (24.5, 17, 9, 6.2)] {
            let half = asin(width / 2 / radius)
            let wave = CGMutablePath()
            wave.addArc(
                center: CGPoint(x: left + width / 2, y: y + radius * cos(half)), radius: radius,
                startAngle: -.pi / 2 - half, endAngle: -.pi / 2 + half, clockwise: false)
            painter.stroke(wave, Colors.waves(dark: painter.isDark), width: 1.7, cap: .round)
        }
    }

    /// `obj.globe` in `art.js`.
    private static func drawGlobe(_ painter: Painter) {
        painter.fill(ellipse(29, 37, 12, 1.8), Colors.shadow)
        let box = CGRect(x: 13.5, y: 3.5, width: 31, height: 31)
        painter.fill(ellipse(29, 19, 15.5, 15.5), Colors.globe, center: CGPoint(x: box.minX + 0.32 * 31, y: box.minY + 0.24 * 31), radius: 0.95 * 31)
        for path in [line((13.5, 19), (44.5, 19)), line((16, 10.8), (42, 10.8)), line((16, 27.2), (42, 27.2)), ellipse(29, 19, 7, 15.5)] {
            painter.stroke(path, Colors.globeLines, width: 0.8)
        }
        painter.stroke(ellipse(29, 19, 15.2, 15.2), Colors.globeLines, width: 0.6)
    }

    private static func line(_ from: (CGFloat, CGFloat), _ to: (CGFloat, CGFloat)) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: from.0, y: from.1), CGPoint(x: to.0, y: to.1)])
        return path
    }
}

/// The places of the board, counted from below and closer together on a low screen. There the names go first.
struct NetworkLayout: Hashable {
    let height: CGFloat
    let scale: CGFloat

    init(_ stage: PictureStage) {
        height = stage.height
        scale = stage.scale
    }

    var showsNames: Bool { scale >= 0.75 }
    var names: CGFloat { (height - 18 * scale).rounded() - 16 }
    /// Top of the three objects, 58 × 40 each.
    var objects: CGFloat { (showsNames ? names - 4 : height - 8) - 40 }
    var way: CGRect { CGRect(x: 83, y: objects + 10, width: 267, height: 20) }
    var firstLink: CGRect { CGRect(x: 83, y: way.minY, width: 106, height: 20) }
    var secondLink: CGRect { CGRect(x: 233, y: way.minY, width: 117, height: 20) }
    var times: CGRect { CGRect(x: 22, y: (objects - 18 * scale).rounded() - 16, width: 376, height: 16) }
    var chart: CGRect { CGRect(x: 0, y: 128, width: 420, height: (times.minY - 6 * scale).rounded() - 128) }
    /// The chart compared with the one on the board.
    var chartScale: CGFloat { chart.height / TrafficScale.height }
    func name(_ middle: CGFloat) -> CGRect {
        let width: CGFloat = middle == 210 ? 200 : 90
        return CGRect(x: middle - width / 2, y: names, width: width, height: 16)
    }
}

// MARK: - Reading

/// What the network picture shows. Two equal readings draw nothing.
struct NetworkReading: Equatable {
    /// The way to the internet. Each state is drawn differently, so none depends on colour.
    enum Route: Equatable {
        case online(delayMs: Double?)
        /// The first check is not finished.
        case checking
        /// The router is there, the internet does not answer.
        case noInternet
        case notConnected
        case wifiOff
    }

    let now: Date
    /// Bytes per second, oldest first, ending with the current reading.
    let down: [ChartPoint]
    let up: [ChartPoint]
    let longestGap: TimeInterval
    let route: Route
    /// "Wi-Fi 88%", "Wi-Fi", "Ethernet".
    let link: String
    /// The name of the network, only shown and never stored.
    let networkName: String?
    var unit = Units.NetworkUnit.bytesPerSecond
    var standard = Units.ByteUnitStandard.si

    static let seconds: TimeInterval = 300

    /// iStats asks every five seconds while the panel is open, and rarely otherwise. An older answer is not one for now.
    static func isStale(_ sample: Sample<NetworkSample>) -> Bool {
        sample.value.probe.map { sample.timestamp.timeIntervalSince($0.timestamp) > 20 } ?? false
    }
}

extension NetworkReading {
    /// - Parameters:
    ///   - history: Downloads and uploads of the last five minutes, oldest first.
    ///   - interface: The connection chosen in Settings. Left out, or no longer there, all of them together.
    init(
        sample: Sample<NetworkSample>, history: [DualChartPoint], interface: String? = nil,
        interval: TimeInterval = 1, unit: Units.NetworkUnit = .bytesPerSecond, standard: Units.ByteUnitStandard = .si
    ) {
        let end = sample.timestamp, time = end.timeIntervalSince1970
        let chosen = sample.value.chosen(interface), before = history.filter { $0.timestamp < time }
        // The number at the top is the reading itself, not what was stored of it.
        func series(_ past: KeyPath<DualChartPoint, Double>, _ now: Double) -> [ChartPoint] {
            (before.map { ChartPoint(timestamp: $0.timestamp, value: $0[keyPath: past]) } + [ChartPoint(timestamp: time, value: now)])
                .filter { $0.value.isFinite && $0.value >= 0 }
        }
        let health = NetworkConnectionEvaluator.fallbackHealth(for: sample.value)
        let route: Route
        if !health.isPathSatisfied { route = sample.value.isWiFiOff == true ? .wifiOff : .notConnected }
        else if health.isProbing || NetworkReading.isStale(sample) { route = .checking }
        else if health.status == .disconnected { route = .noInternet }
        else { route = .online(delayMs: health.latencyMs) }
        let kind = chosen?.type ?? sample.value.primaryType ?? (sample.value.wifiDetails != nil ? .wifi : .other)
        let signal = kind == .wifi ? sample.value.wifiDetails?.signalPercent.map { " \($0)%" } ?? "" : ""
        self.init(
            now: end, down: series(\.primary, chosen?.bytesInPerSec ?? sample.value.totalBytesInPerSec),
            up: series(\.secondary, chosen?.bytesOutPerSec ?? sample.value.totalBytesOutPerSec),
            longestGap: SmoothCurve.longestGap(interval: interval), route: route, link: kind.displayName + signal,
            networkName: kind == .wifi ? sample.value.wifiDetails?.ssid : nil, unit: unit, standard: standard)
    }

    var routerName: String {
        if route == .notConnected || route == .wifiOff { return "No network" }
        // A network without a name is reached all the same.
        return networkName ?? "Router"
    }

    /// "20 MB/s" at the upper line.
    func label(_ shown: Traffic.Shown) -> String {
        let top = rate(shown.topBytes)
        return (top.number.hasSuffix(".0") ? String(top.number.dropLast(2)) : top.number) + " " + top.unit
    }

    var start: Date { now.addingTimeInterval(-Self.seconds) }

    /// The speed as the number on show, and its unit.
    func rate(_ bytesPerSec: Double) -> (number: String, unit: String) {
        let parts = Units.rateComponents(bytesPerSec, unit: unit, standard: standard)
        let isLarge = parts.unit.hasPrefix("M") || parts.unit.hasPrefix("G") || parts.unit.hasPrefix("T")
        return (String(format: isLarge && parts.value < 99.95 ? "%.1f" : "%.0f", parts.value), parts.unit)
    }

    /// The stored reading at a moment, or the current one.
    func read(_ points: [ChartPoint], at moment: TimeInterval?) -> ChartPoint? {
        guard let moment, moment < now.timeIntervalSince1970 else {
            return points.last.flatMap { $0.timestamp == now.timeIntervalSince1970 ? $0 : nil }
        }
        return HistorySeries.near(moment, in: points).filter { abs($0.timestamp - moment) <= longestGap / 2 }
            .min { abs($0.timestamp - moment) < abs($1.timestamp - moment) }
    }
}

// MARK: - Live layer

/// Downloads above the line and uploads below it.
enum Traffic {
    struct Shown: Hashable {
        let layout: NetworkLayout
        let isPaused: Bool
        let down: CalmCurve
        let up: CalmCurve
        let scale: TrafficScale
        /// Speeds of the two dotted lines, the upper one labelled.
        var base: Double

        func hash(into hasher: inout Hasher) {
            hasher.combine(layout)
            hasher.combine(scale.topSpeed)
            for run in down.runs + up.runs { hasher.combine(run.last?.y) }
        }

        init(_ reading: NetworkReading?, stage: PictureStage) {
            layout = NetworkLayout(stage)
            isPaused = stage.moment == .paused
            func curve(_ points: [ChartPoint]) -> CalmCurve {
                guard let reading else { return CalmCurve(points: [], from: .distantPast, to: .distantPast, steps: 1, longestGap: 1) }
                return CalmCurve(points: points, from: reading.start, to: reading.now, steps: 75, longestGap: max(reading.longestGap, 6))
            }
            down = curve(reading?.down ?? [])
            up = curve(reading?.up ?? [])
            func most(_ curve: CalmCurve) -> Double { curve.runs.joined().map(\.y).max() ?? 0 }
            // A round number in the unit it is written in.
            let isBits = reading?.unit == .bitsPerSecond
            let factor = isBits ? 8.0 : 1
            let base: Double = isBits || reading?.standard != .iec ? 1000 : 1024
            scale = TrafficScale(down: most(down) * factor, up: most(up) * factor, base: base, quietest: 100_000 * factor)
            self.base = factor
        }

        var middle: CGFloat { layout.chart.minY + scale.baseline * layout.chartScale }
        /// The labelled speed.
        var top: CGFloat { layout.chart.minY + TrafficScale.top * layout.chartScale }
        func y(down bytes: Double) -> CGFloat { middle - 1 - scale.length(bytes * base) * layout.chartScale }
        func y(up bytes: Double) -> CGFloat { middle + 1 + scale.length(bytes * base) * layout.chartScale }
        /// The labelled speed in bytes.
        var topBytes: Double { scale.topSpeed / base }
    }

    static func draw(_ shown: Shown, with painter: Painter) { 
        // The light of a line ends with the chart, as in the drawing on the board.
        painter.within(CGPath(rect: shown.layout.chart, transform: nil)) {
            painter.dimmed(if: shown.isPaused) { drawReading(shown, painter) }
        }
    }

    private static func drawReading(_ shown: Shown, _ painter: Painter) {
        let area = shown.layout.chart
        let dark = painter.isDark, skin = CutawayPalette.Skin(for: NetworkArt.destination, dark: dark)
        let middle = shown.middle, right = area.maxX
        func across(_ y: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: 0, y: y), CGPoint(x: right, y: y)])
            return path
        }
        let top = middle - shown.top
        for height in [top, top / 2] where height == top || height >= 16 {
            painter.stroke(across(middle - height), skin.text.withAlpha(0.22), width: 1, dash: [1, 4])
        }
        side(shown.down, in: area, zero: middle - 1, y: shown.y(down:), fill: CutawayPalette.downloadFill(dark: dark),
             line: CutawayPalette.downloadLine(dark: dark), glow: skin.accent, spread: 7, strength: dark ? 0.3 : 0.12, painter)
        side(shown.up, in: area, zero: middle + 1, y: shown.y(up:), fill: CutawayPalette.uploadFill(dark: dark),
             line: CutawayPalette.uploadLine(dark: dark), glow: CutawayPalette.uploadLine(dark: dark), spread: 6, strength: dark ? 0.26 : 0.12, painter)
        painter.stroke(across(middle), skin.text.withAlpha(0.4), width: 1)
    }

    private static func side(
        _ curve: CalmCurve, in area: CGRect, zero: CGFloat, y: (Double) -> CGFloat, fill: [Painter.Stop], line: iStatsCore.RGBColor,
        glow: iStatsCore.RGBColor, spread: CGFloat, strength: CGFloat, _ painter: Painter
    ) {
        for run in curve.runs {
            let points = run.map { CGPoint(x: $0.x * area.width, y: y($0.y)) }
            guard points.count > 1 else {
                let dot = CGRect(x: points[0].x - 1, y: points[0].y - 1, width: 2, height: 2)
                painter.fill(CGPath(ellipseIn: dot, transform: nil), line)
                continue
            }
            let path = CGMutablePath()
            path.addCurve(through: points)
            let filled = path.mutableCopy() ?? CGMutablePath()
            filled.addLine(to: CGPoint(x: points[points.count - 1].x, y: zero))
            filled.addLine(to: CGPoint(x: points[0].x, y: zero))
            filled.closeSubpath()
            painter.fillDown(filled, fill)
            painter.glowingLine(path, color: line, glow: glow, width: 2, spread: spread, strength: strength)
        }
    }
}

// MARK: - Route

/// The dotted way between the objects, with frosted pills for its two readings.
enum RouteWay {
    struct Link: Hashable {
        enum State { case whole, waiting, broken }
        let text: String?
        let state: State

        /// Pill and cross in the room between two objects, on whole points.
        func pill(in room: CGRect) -> CGRect? {
            guard let text else { return nil }
            let width = min(room.width, Cutaway.Typography.smallest.width(of: text) + 16 + (state == .broken ? 15 : 0))
            return CGRect(x: room.minX + ((room.width - width) / 2).rounded(.down), y: room.minY, width: width, height: room.height)
        }

        var spoken: String { text.map { state == .broken ? "Broken: \($0)" : $0 } ?? "Connection not known" }
    }

    struct Shown: Hashable {
        let layout: NetworkLayout
        let isPaused: Bool
        let first: Link
        let second: Link

        init(_ reading: NetworkReading?, stage: PictureStage) {
            layout = NetworkLayout(stage)
            isPaused = stage.moment == .paused
            let link = Link(text: reading?.link, state: .whole), unknown = Link(text: nil, state: .waiting)
            switch reading?.route {
            case .online(let delay): (first, second) = (link, Link(text: delay.map { "\(Int($0.rounded())) ms" } ?? "Online", state: .whole))
            case .checking: (first, second) = (link, Link(text: "Checking", state: .waiting))
            case .noInternet: (first, second) = (link, Link(text: "No answer", state: .broken))
            case .notConnected: (first, second) = (Link(text: "Offline", state: .broken), unknown)
            case .wifiOff: (first, second) = (Link(text: "Wi-Fi off", state: .broken), unknown)
            case nil: (first, second) = (unknown, unknown)
            }
        }
    }

    static func draw(_ shown: Shown, with painter: Painter) {
        for (link, room) in [(shown.first, shown.layout.firstLink), (shown.second, shown.layout.secondLink)] {
            let skin = CutawayPalette.Skin(for: NetworkArt.destination, dark: painter.isDark)
            let color = link.state == .whole ? skin.accent : skin.text.withAlpha(0.3)
            let pill = link.pill(in: room)
            // Broken: faint, and with a hole beside the pill.
            let gap: CGFloat = link.state == .broken ? 9 : 5
            painter.dimmed(if: shown.isPaused) {
                if let pill {
                    dots(from: room.minX, to: pill.minX - gap, y: room.midY, color, painter)
                    dots(from: pill.maxX + gap, to: room.maxX, y: room.midY, color, painter)
                } else { dots(from: room.minX, to: room.maxX, y: room.midY, color, painter) }
            }
            guard let pill else { continue }
            painter.frosted(pill, radius: 10, of: NetworkArt.destination)
            if link.state == .broken {
                let cross = PartIcon.cross.path(in: CGRect(x: pill.minX + 8, y: pill.midY - 6, width: 12, height: 12))
                painter.stroke(cross, CutawayPalette.attention(dark: painter.isDark), width: 1.7, cap: .round)
            }
        }
    }

    /// Whole dots 6 pt apart that fill the width evenly (`background-repeat: round`).
    private static func dots(from start: CGFloat, to end: CGFloat, y: CGFloat, _ color: iStatsCore.RGBColor, _ painter: Painter) {
        guard end - start >= 3 else { return }
        let count = max(1, Int(((end - start) / 6).rounded())), step = (end - start) / CGFloat(count)
        let path = CGMutablePath()
        for index in 0..<count { path.addEllipse(in: CGRect(x: start + (CGFloat(index) + 0.5) * step - 1.3, y: y - 1.3, width: 2.6, height: 2.6)) }
        painter.fill(path, color)
    }
}

// MARK: - Picture

struct NetworkPicture: View {
    /// Nil until the first reading.
    let reading: NetworkReading?
    var stage = PictureStage.full(NetworkArt.destination)
    /// The moment pointed at. Not watched: only AppKit numbers and the line of the chart follow it.
    let pointer: ChartScrub
    var cache: PictureCache = .shared

    static let chart = "traffic"
    private let colors = Cutaway.colors(for: NetworkArt.destination)

    var body: some View {
        let reading = stage.showsReading ? reading : nil, layout = NetworkLayout(stage)
        LayeredPicture(art: NetworkArt(stage: stage), size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                if let reading {
                    speed("Down", .down, reading.down, reading, Self.color(CutawayPalette.downloadText))
                        .place(CGRect(x: 22, y: 52, width: 207, height: 64)).accessibilitySortPriority(9)
                    speed("Up", .up, reading.up, reading, Self.color(CutawayPalette.uploadText))
                        .place(CGRect(x: 241, y: 52, width: 173, height: 64)).accessibilitySortPriority(8)
                    numbers(reading, layout)
                } else {
                    // Says why there is nothing to see, on every tab.
                    PictureHeadline(stage: stage, number: nil, unit: "MB/s", sentence: nil, spokenValue: nil).accessibilitySortPriority(9)
                }
                if stage.showsDrawing {
                    let shown = Traffic.Shown(reading, stage: stage), way = RouteWay.Shown(reading, stage: stage)
                    PictureLiveLayer(reading: shown, area: layout.chart, draw: Traffic.draw).place(layout.chart).accessibilityHidden(true)
                    PictureLiveLayer(reading: way, area: layout.way, draw: RouteWay.draw).place(layout.way).accessibilityHidden(true)
                    if let reading { traffic(reading, shown) }
                    route(reading, way)
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    static func color(_ role: (Bool) -> iStatsCore.RGBColor) -> Color {
        Color(nsColor: Cutaway.dynamic(light: role(false), dark: role(true)))
    }

    // MARK: Speeds

    /// The number at the top of one direction. The numbers themselves follow the pointer in `numbers`.
    private func speed(_ name: String, _ icon: PartIcon, _ points: [ChartPoint], _ reading: NetworkReading, _ color: Color) -> some View {
        let value = reading.read(points, at: nil).map { reading.rate($0.value) }
        return HStack(spacing: 4) {
            icon.view(size: 15, lineWidth: 2.2)
            Text(name).cutaway(Cutaway.Typography.bodyStrong)
        }
        .foregroundStyle(color)
        .frame(height: 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value.map { "\($0.number) \($0.unit)" } ?? "no reading")\(stage.moment == .paused ? ", paused" : "")")
    }

    /// Both speeds, and the time they belong to.
    private func numbers(_ reading: NetworkReading, _ layout: NetworkLayout) -> some View {
        let isPaused = stage.moment == .paused, showsTime = stage.showsDrawing
        return PointedText(destination: NetworkArt.destination, items: { moment in
            var items = [(reading.down, 20.0), (reading.up, 239)].flatMap { points, x -> [PointedText.Item] in
                let rate = reading.read(points, at: moment).map { reading.rate($0.value) }, number = rate?.number ?? "—"
                let style = Cutaway.Typography.trafficNumber, place = CGRect(x: x, y: 68, width: 170, height: 48)
                return [
                    .init(text: number, style: style, isQuiet: isPaused, place: place),
                    .init(text: rate?.unit ?? "", style: Cutaway.Typography.trafficUnit, isQuiet: true,
                          place: place.offsetBy(dx: PointedText.width(number, style) + 4, dy: 0), baseline: PointedText.baseline(of: style, in: place)),
                ]
            }
            if showsTime {
                let ago = moment.map { Self.age(reading.now.timeIntervalSince1970 - $0) }
                items.append(.init(text: ago ?? (isPaused ? "paused" : "now"), style: Cutaway.Typography.smallStrong, place: layout.times, side: .right))
            }
            return items
        }, scrub: pointer)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Traffic

    @ViewBuilder
    private func traffic(_ reading: NetworkReading, _ shown: Traffic.Shown) -> some View {
        let area = shown.layout.chart
        quiet(reading.label(shown), Cutaway.Typography.smallest, weight: .regular)
            .place(CGRect(x: 20, y: shown.top - 15, width: 120, height: 14), alignment: .leading)
            .accessibilityHidden(true)
        quiet("5 min ago", Cutaway.Typography.small)
            .place(shown.layout.times, alignment: .leading)
            .accessibilityHidden(true)
        ChartPointerSurface(target: Self.target(reading, shown, pointer))
            .place(area)
            .accessibilitySortPriority(7)
    }

    static func target(_ reading: NetworkReading, _ shown: Traffic.Shown, _ pointer: ChartScrub) -> ChartPointerView.Target {
        let area = shown.layout.chart, start = reading.start.timeIntervalSince1970, end = reading.now.timeIntervalSince1970
        func rate(_ points: [ChartPoint], _ moment: TimeInterval?) -> String {
            reading.read(points, at: moment).map { reading.rate($0.value) }.map { "\($0.number) \($0.unit)" } ?? "no reading"
        }
        func most(_ points: [ChartPoint]) -> String {
            let rate = reading.rate(points.map(\.value).max() ?? 0)
            return "\(rate.number) \(rate.unit)"
        }
        return .init(
            chart: chart, plot: ChartPlot(start: start, end: end, maximum: 1, rect: CGRect(origin: .zero, size: area.size)),
            points: reading.down.filter { $0.timestamp >= start }, longestGap: reading.longestGap, scrub: pointer, destination: NetworkArt.destination,
            lineStrength: 1, lineWidth: 1.5,
            dots: { moment in
                let x = (moment - start) / NetworkReading.seconds
                return [
                    shown.down.height(at: x).map { ChartPointer.Dot(y: shown.y(down: $0) - area.minY, ink: .accent) },
                    shown.up.height(at: x).map { ChartPointer.Dot(y: shown.y(up: $0) - area.minY, ink: .upload) },
                ].compactMap { $0 }
            },
            summary: "Traffic over the last 5 minutes. Downloads reached \(most(reading.down)), uploads \(most(reading.up))",
            spoken: { moment in
                "\(moment.map { age(end - $0) } ?? "now"), down \(rate(reading.down, moment)), up \(rate(reading.up, moment))"
            })
    }

    static func age(_ seconds: Double) -> String {
        guard seconds >= 0.5 else { return "now" }
        let whole = Int(seconds.rounded())
        return whole < 60 ? "\(whole) s ago" : "\(whole / 60) m \(whole % 60) s ago"
    }

    private func quiet(_ text: String, _ style: Cutaway.Typography.Style, weight: Font.Weight? = nil) -> some View {
        Text(text).font(weight.map { style.font.weight($0) } ?? style.font).tracking(style.tracking)
            .foregroundStyle(colors.secondTextOnLight).lineLimit(1)
    }

    // MARK: Route

    @ViewBuilder
    private func route(_ reading: NetworkReading?, _ way: RouteWay.Shown) -> some View {
        let layout = way.layout
        name("This Mac", 48, layout, priority: 6)
        link(way.first, layout.firstLink, priority: 5)
        name(reading?.routerName ?? "Router", 210, layout, priority: 4)
        link(way.second, layout.secondLink, priority: 3)
        name("Internet", 372, layout, priority: 2)
    }

    private func link(_ link: RouteWay.Link, _ room: CGRect, priority: Double) -> some View {
        let pill = link.pill(in: room) ?? room
        return Text(link.text ?? "").cutaway(Cutaway.Typography.smallest).foregroundStyle(colors.text).lineLimit(1).fixedSize()
            .place(CGRect(x: pill.minX, y: pill.minY, width: pill.width - 8, height: pill.height), alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(link.spoken)
            .accessibilitySortPriority(priority)
    }

    /// Centred below its object. The middle one has room for a long name. A low screen keeps only the spoken names.
    private func name(_ text: String, _ middle: CGFloat, _ layout: NetworkLayout, priority: Double) -> some View {
        Text(text).cutaway(Cutaway.Typography.smallStrong).foregroundStyle(colors.text).lineLimit(1).truncationMode(.middle)
            .opacity(layout.showsNames ? 1 : 0)
            .place(layout.showsNames ? layout.name(middle) : CGRect(x: middle - 29, y: layout.objects, width: 58, height: 40), alignment: .center)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilitySortPriority(priority)
    }
}

// MARK: - Gallery

#if DEBUG
/// The boards' own series in MB/s, before smoothing, printed from `part3.js`.
enum BoardSeries {
    static let down: [Double] = [
        8.635, 10.01, 11.32, 11.91, 11.36, 9.976, 8.658, 8.412, 9.706, 12.15, 14.92, 17.29, 18.87, 19.62, 19.92, 20.19,
        20.46, 20.38, 19.65, 18.33, 16.75, 15.15, 13.67, 12.44, 11.44, 10.32, 8.828, 7.143, 5.602, 4.371, 3.389, 2.626,
        2.093, 1.882, 2.081, 2.813, 4.053, 5.537, 6.642, 6.81, 5.963, 4.782, 4.241, 5.397, 8.528, 12.68, 16.39, 18.92,
        20.38, 21, 20.92, 20.46, 19.92, 19.65, 19.75, 20.05, 20.22, 19.81, 18.48, 16.31, 14, 12.56, 12.36, 13.03,
        13.95, 14.75, 15.6, 16.42, 16.9, 16.83, 16.4, 15.71, 14.63, 13.57, 12.4,
    ]
    static let up: [Double] = [
        0.7945, 0.9468, 1.345, 2.023, 2.784, 3.36, 3.633, 3.692, 3.685, 3.745, 3.917, 4.101, 4.2, 4.193, 4.104, 3.969,
        3.811, 3.632, 3.405, 3.109, 2.787, 2.52, 2.371, 2.361, 2.448, 2.539, 2.537, 2.407, 2.237, 2.149, 2.206, 2.319,
        2.335, 2.187, 1.955, 1.807, 1.867, 2.193, 2.712, 3.188, 3.406, 3.333, 3.06, 2.741, 2.529, 2.559, 2.812, 3.13,
        3.336, 3.329, 3.119, 2.801, 2.466, 2.215, 2.091, 2.08, 2.077, 1.983, 1.775, 1.525, 1.326, 1.222, 1.198, 1.208,
        1.215, 1.199, 1.154, 1.077, 1.004, 1.022, 1.165, 1.372, 1.567, 1.691, 1.8,
    ]
    static let read: [Double] = [
        76.32, 82.96, 87.25, 87.19, 83.12, 77.37, 71.61, 66.9, 64.3, 65.01, 68.72, 75.54, 84.91, 92.98, 94.89, 89.41,
        81.06, 75.14, 73.48, 73.97, 73.53, 71.55, 69.62, 68.84, 69.31, 71.06, 74.44, 79.01, 82.72, 84,
    ]
    static let write: [Double] = [
        19.39, 19.73, 19.79, 19.45, 18.87, 18.15, 17.35, 16.56, 16.11, 16.35, 17.46, 18.69, 19.17, 18.58, 17.53, 16.72,
        16.17, 15.33, 14.16, 13.29, 13.27, 13.95, 14.56, 14.7, 14.94, 16.09, 18.1, 20.19, 21.57, 22,
    ]
}

private extension CutawayPalette.Skin {
    // A skin does not know its mode, but its card does.
    var isDark: Bool { card.alpha < 0.3 }
    var download: iStatsCore.RGBColor { CutawayPalette.downloadText(dark: isDark) }
    var upload: iStatsCore.RGBColor { CutawayPalette.uploadText(dark: isDark) }
}

extension NetworkReading {
    /// The board's reading, or its traffic changed by `speed`.
    static func board(
        _ route: Route = .online(delayMs: 14), link: String = "Wi-Fi 88%", name: String? = "Home-5G", speed: (Double) -> Double = { $0 }
    ) -> NetworkReading {
        let now = BoardMoment.now
        func points(_ megabytes: [Double]) -> [ChartPoint] {
            megabytes.enumerated().map {
                ChartPoint(timestamp: now.timeIntervalSince1970 - Double(megabytes.count - 1 - $0.offset) * 300 / 74, value: speed($0.element) * 1e6)
            }
        }
        return NetworkReading(now: now, down: points(BoardSeries.down), up: points(BoardSeries.up), longestGap: 10, route: route, link: link, networkName: name)
    }
}

extension GalleryPart {
    static let network: GalleryPart = {
        let full = PictureStage.full(NetworkArt.destination)
        var paused = full, missing = full, first = full
        paused.moment = .paused
        missing.moment = .missing("No network reading. macOS is not reporting it right now.")
        first.moment = .first
        return GalleryPart(
            name: "network", destination: NetworkArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                networkCase("board", .board(), full), networkCase("0", .board { _ in 0 }, full), networkCase("50", .board { $0 / 2 }, full),
                networkCase("100", .board { _ in 20 }, full),
                networkCase("checking", .board(.checking, link: "Ethernet", name: nil), full), networkCase("no-answer", .board(.noInternet), full),
                networkCase("offline", .board(.notConnected, name: nil) { _ in 0 }, full), networkCase("wifi-off", .board(.wifiOff, name: nil) { _ in 0 }, full),
                networkCase("long-name", .board(name: "A network with quite a long name"), full),
                networkCase("paused", .board(), paused), networkCase("missing", nil, missing), networkCase("first", nil, first),
                networkCase("low", .board(), BoardMoment.low(NetworkArt.destination)),
                networkCase("low-60", .board(), BoardMoment.low(NetworkArt.destination, scale: 0.6)),
            ])
    }()

    private static func networkCase(_ name: String, _ reading: NetworkReading?, _ stage: PictureStage) -> GalleryCase {
        let art = NetworkArt(stage: stage), shown = Traffic.Shown(reading, stage: stage), way = RouteWay.Shown(reading, stage: stage)
        return GalleryCase(
            name: name, board: "A-Network",
            picture: { AnyView(NetworkPicture(reading: reading, stage: stage, pointer: ChartScrub(), cache: $0).onPanelLight(stage, cache: $0)) },
            ground: {
                art.drawBack($0)
                Traffic.draw(shown, with: $0)
                RouteWay.draw(way, with: $0)
            },
            fixed: art.drawBack, places: [art.layout.chart, art.layout.way], texts: networkTexts(reading, stage, shown, way))
    }

    private static func networkTexts(_ reading: NetworkReading?, _ stage: PictureStage, _ shown: Traffic.Shown, _ way: RouteWay.Shown) -> [GalleryText] {
        typealias Style = Cutaway.Typography
        let layout = way.layout
        var texts: [GalleryText?] = []
        if let reading {
            for (name, x, points, color) in [("Down", 22.0, reading.down, \CutawayPalette.Skin.download), ("Up", 241, reading.up, \.upload)] {
                let rate = reading.rate(points.last?.value ?? 0)
                texts += [
                    .init(name: name, rect: CGRect(x: x, y: 52, width: 60, height: 16), color: color),
                    .written("\(name), number", rate.number + ".", Style.trafficNumber, in: CGRect(x: x - 2, y: 70, width: 180, height: 42),
                             color: stage.moment == .paused ? \.secondTextOnLight : \.text, isLarge: true),
                    .init(name: "\(name), unit", rect: CGRect(x: x + 24, y: 92, width: 116, height: 22), color: \.secondTextOnLight),
                ]
            }
            texts += [
                .written("top speed", reading.label(shown), Style.smallest, in: CGRect(x: 20, y: shown.top - 15, width: 120, height: 14), color: \.secondTextOnLight),
                .written("start", "5 min ago", Style.small, in: layout.times, color: \.secondTextOnLight),
                .written("end", stage.moment == .paused ? "paused" : "now", Style.smallStrong, in: layout.times, .trailing),
            ]
        } else { texts += GalleryText.headline(hasReading: false) }
        for (link, room) in [(way.first, layout.firstLink), (way.second, layout.secondLink)] {
            if let pill = link.pill(in: room) {
                texts.append(.written("link", link.text, Style.smallest, in: CGRect(x: pill.minX, y: pill.minY + 2, width: pill.width - 8, height: 16), .trailing))
            }
        }
        if layout.showsNames {
            for (name, middle) in [("This Mac", 48.0), (reading?.routerName ?? "Router", 210), ("Internet", 372)] {
                texts.append(.written("name", name, Style.smallStrong, in: layout.name(middle), .center))
            }
        }
        return texts.compactMap { $0 }
    }
}
#endif
