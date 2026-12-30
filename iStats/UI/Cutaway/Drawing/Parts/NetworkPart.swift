import SwiftUI
import iStatsCore

/// The Network picture: down and up over five minutes on one scale, and the way from this Mac to the internet.
/// Measures are those of the board `A-Network`.
struct NetworkArt: PictureArt {
    static let destination = PanelDestination.category(.network)
    /// The three objects, 58 × 40 each. Their names are centred below them.
    static let laptop = CGPoint(x: 19, y: 294)
    static let router = CGPoint(x: 181, y: 294)
    static let globe = CGPoint(x: 343, y: 294)

    let id = "network"

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        for (place, draw) in [(Self.laptop, Self.drawLaptop), (Self.router, Self.drawRouter), (Self.globe, Self.drawGlobe)] {
            painter.context.saveGState()
            painter.context.translateBy(x: place.x, y: place.y)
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
}

extension NetworkReading {
    /// - Parameters:
    ///   - interface: The connection chosen in Settings. Left out, all of them together.
    ///   - isWiFiOff: Nil if nobody knows. The network readings do not say it yet.
    init(
        sample: Sample<NetworkSample>, history: [Sample<NetworkSample>], interface: String? = nil, isWiFiOff: Bool? = nil,
        interval: TimeInterval = 1, unit: Units.NetworkUnit = .bytesPerSecond, standard: Units.ByteUnitStandard = .si
    ) {
        let end = sample.timestamp
        let all = history.filter { $0.timestamp < end && end.timeIntervalSince($0.timestamp) <= Self.seconds + 10 } + [sample]
        func series(_ total: KeyPath<NetworkSample, Double>, _ one: KeyPath<InterfaceThroughput, Double>) -> [ChartPoint] {
            all.compactMap { entry in
                let value = interface.map { name in entry.value.interfaces.first { $0.interfaceName == name }?[keyPath: one] } ?? entry.value[keyPath: total]
                return value.flatMap { $0.isFinite && $0 >= 0 ? ChartPoint(timestamp: entry.timestamp.timeIntervalSince1970, value: $0) : nil }
            }
        }
        let health = NetworkConnectionEvaluator.fallbackHealth(for: sample.value)
        let route: Route
        if !health.isPathSatisfied { route = isWiFiOff == true ? .wifiOff : .notConnected }
        else if health.isProbing { route = .checking }
        else if health.status == .disconnected { route = .noInternet }
        else { route = .online(delayMs: health.latencyMs) }
        let kind = sample.value.primaryType ?? (sample.value.wifiDetails != nil ? .wifi : .other)
        let signal = kind == .wifi ? sample.value.wifiDetails?.signalPercent.map { " \($0)%" } ?? "" : ""
        self.init(
            now: end, down: series(\.totalBytesInPerSec, \.bytesInPerSec), up: series(\.totalBytesOutPerSec, \.bytesOutPerSec),
            longestGap: SmoothCurve.longestGap(interval: interval), route: route, link: kind.displayName + signal,
            networkName: kind == .wifi ? sample.value.wifiDetails?.ssid : nil, unit: unit, standard: standard)
    }

    var start: Date { now.addingTimeInterval(-Self.seconds) }

    /// The speed as the number on show, and its unit.
    func rate(_ bytesPerSec: Double) -> (number: String, unit: String) {
        let parts = Units.rateComponents(bytesPerSec, unit: unit, standard: standard)
        let isLarge = parts.unit.hasPrefix("M") || parts.unit.hasPrefix("G") || parts.unit.hasPrefix("T")
        return (String(format: isLarge && parts.value < 99.95 ? "%.1f" : "%.0f", parts.value), parts.unit)
    }

    func read(_ points: [ChartPoint], at scrub: ScrubModel) -> ChartPoint? {
        guard let moment = scrub.moment, moment < now.timeIntervalSince1970 else {
            return points.last.flatMap { $0.timestamp == now.timeIntervalSince1970 ? $0 : nil }
        }
        return scrub.reading(in: points, longestGap: longestGap)
    }
}

// MARK: - Live layer

/// Downloads above the line and uploads below it.
enum Traffic {
    static let area = CGRect(x: 0, y: 128, width: 420, height: TrafficScale.height)

    struct Shown: Equatable {
        let down: CalmCurve
        let up: CalmCurve
        let scale: TrafficScale
        /// Speeds of the two dotted lines, the upper one labelled.
        var base: Double

        init(_ reading: NetworkReading?) {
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

        func y(down bytes: Double) -> CGFloat { Traffic.area.minY + scale.baseline - 1 - scale.length(bytes * base) }
        func y(up bytes: Double) -> CGFloat { Traffic.area.minY + scale.baseline + 1 + scale.length(bytes * base) }
        /// The labelled speed in bytes.
        var topBytes: Double { scale.topSpeed / base }
    }

    static func draw(_ shown: Shown, with painter: Painter) {
        let dark = painter.isDark, skin = CutawayPalette.Skin(for: NetworkArt.destination, dark: dark)
        let middle = area.minY + scale(shown), right = area.maxX
        func across(_ y: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: 0, y: y), CGPoint(x: right, y: y)])
            return path
        }
        let top = shown.scale.length(shown.scale.topSpeed)
        for height in [top, top / 2] where height == top || height >= 16 {
            painter.stroke(across(middle - height), skin.text.withAlpha(0.22), width: 1, dash: [1, 4])
        }
        side(shown.down, zero: middle - 1, y: shown.y(down:), fill: CutawayPalette.downloadFill(dark: dark),
             line: CutawayPalette.downloadLine(dark: dark), glow: skin.accent, spread: 7, strength: dark ? 0.3 : 0.12, painter)
        side(shown.up, zero: middle + 1, y: shown.y(up:), fill: CutawayPalette.uploadFill(dark: dark),
             line: CutawayPalette.uploadLine(dark: dark), glow: CutawayPalette.uploadLine(dark: dark), spread: 6, strength: dark ? 0.26 : 0.12, painter)
        painter.stroke(across(middle), skin.text.withAlpha(0.4), width: 1)
    }

    private static func scale(_ shown: Shown) -> CGFloat { shown.scale.baseline }

    private static func side(
        _ curve: CalmCurve, zero: CGFloat, y: (Double) -> CGFloat, fill: [Painter.Stop], line: iStatsCore.RGBColor,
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
            let area = path.mutableCopy() ?? CGMutablePath()
            area.addLine(to: CGPoint(x: points[points.count - 1].x, y: zero))
            area.addLine(to: CGPoint(x: points[0].x, y: zero))
            area.closeSubpath()
            painter.fillDown(area, fill)
            painter.glowingLine(path, color: line, glow: glow, width: 2, spread: spread, strength: strength)
        }
    }
}

// MARK: - Picture

struct NetworkPicture: View {
    /// Nil until the first reading.
    let reading: NetworkReading?
    var problem: String?
    /// The moment pointed at, which the whole panel shows.
    @Binding var scrub: ScrubModel
    var height: CGFloat = Cutaway.Size.panelHeight
    var cache: PictureCache = .shared

    static let chart = "traffic"
    private let colors = Cutaway.colors(for: NetworkArt.destination)

    var body: some View {
        let shown = Traffic.Shown(reading)
        LayeredPicture(
            art: NetworkArt(), size: CGSize(width: Cutaway.Size.panelWidth, height: height), ground: colors.base, cache: cache
        ) {
            ZStack(alignment: .topLeading) {
                speed("Down", .down, reading?.down, Self.color(CutawayPalette.downloadText)).at(CGRect(x: 22, y: 52, width: 207, height: 64))
                speed("Up", .up, reading?.up, Self.color(CutawayPalette.uploadText)).at(CGRect(x: 241, y: 52, width: 173, height: 64))
                ReadingLayer(area: Traffic.area, shown: shown, draw: Traffic.draw).at(Traffic.area).accessibilityHidden(true)
                if let reading { traffic(reading, shown) } else { waiting }
                route
            }
            .frame(width: Cutaway.Size.panelWidth, height: height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    static func color(_ role: (Bool) -> iStatsCore.RGBColor) -> Color {
        Color(nsColor: Cutaway.dynamic(light: role(false), dark: role(true)))
    }

    // MARK: Speeds

    private func speed(_ name: String, _ icon: PartIcon, _ points: [ChartPoint]?, _ color: Color) -> some View {
        let value = problem == nil ? reading.flatMap { reading in points.flatMap { reading.read($0, at: scrub) }.map { reading.rate($0.value) } } : nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                icon.view(size: 15, lineWidth: 2.2)
                Text(name).style(Cutaway.Typography.bodyStrong)
            }
            .foregroundStyle(color)
            .frame(height: 16)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value?.number ?? "—").style(Cutaway.Typography.trafficNumber).foregroundStyle(colors.text)
                Text(value?.unit ?? "").style(Cutaway.Typography.trafficUnit).foregroundStyle(colors.secondTextOnLight)
            }
            .fixedSize()
            .frame(height: 48)
            .padding(.leading, -2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value.map { "\($0.number) \($0.unit)" } ?? "no reading")")
    }

    // MARK: Traffic

    @ViewBuilder
    private func traffic(_ reading: NetworkReading, _ shown: Traffic.Shown) -> some View {
        let area = Traffic.area
        let moment = scrub.moment.flatMap { $0 >= reading.start.timeIntervalSince1970 && $0 < reading.now.timeIntervalSince1970 ? $0 : nil }
        let top = reading.rate(shown.topBytes)
        quiet((top.number.hasSuffix(".0") ? String(top.number.dropLast(2)) : top.number) + " " + top.unit, Cutaway.Typography.smallest, weight: .regular)
            .at(CGRect(x: 20, y: area.minY + TrafficScale.top - 15, width: 120, height: 14), .leading)
            .accessibilityHidden(true)
        if let moment {
            let x = (moment - reading.start.timeIntervalSince1970) / NetworkReading.seconds
            Rectangle().fill(colors.text).at(CGRect(x: x * area.width - 0.75, y: area.minY, width: 1.5, height: area.height))
            if let y = shown.down.height(at: x) {
                ScrubDot(color: colors.accent, edge: colors.solidCard, radius: 4.5).position(x: x * area.width, y: shown.y(down: y))
            }
            if let y = shown.up.height(at: x) {
                ScrubDot(color: Self.color(CutawayPalette.uploadLine), edge: colors.solidCard, radius: 4.5).position(x: x * area.width, y: shown.y(up: y))
            }
        }
        HStack(spacing: 0) {
            quiet("5 min ago", Cutaway.Typography.small)
            Spacer()
            Text(Self.age(moment.map { reading.now.timeIntervalSince1970 - $0 })).style(Cutaway.Typography.smallStrong).foregroundStyle(colors.text)
        }
        .at(CGRect(x: 22, y: 260, width: 376, height: 16), .center)
        .accessibilityHidden(true)
        Color.clear.contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    let moment = reading.start.timeIntervalSince1970 + point.x / area.width * NetworkReading.seconds
                    scrub.point(at: moment, on: Self.chart, points: reading.down, longestGap: reading.longestGap)
                case .ended: scrub.leave(Self.chart)
                }
            }
            .at(area)
            .accessibilityElement()
            .accessibilityLabel("Traffic over the last 5 minutes")
            .accessibilityValue("Downloads reached \(most(reading.down, reading)), uploads \(most(reading.up, reading))")
    }

    private func most(_ points: [ChartPoint], _ reading: NetworkReading) -> String {
        let rate = reading.rate(points.map(\.value).max() ?? 0)
        return "\(rate.number) \(rate.unit)"
    }

    static func age(_ seconds: Double?) -> String {
        guard let seconds, seconds >= 0.5 else { return "now" }
        let whole = Int(seconds.rounded())
        return whole < 60 ? "\(whole) s ago" : "\(whole / 60) m \(whole % 60) s ago"
    }

    /// Below the empty chart, so that a missing reading explains itself.
    private var waiting: some View {
        quiet(problem ?? "Taking the first reading.", Cutaway.Typography.small)
            .at(CGRect(x: 22, y: 260, width: 376, height: 16), .leading)
    }

    private func quiet(_ text: String, _ style: Cutaway.Typography.Style, weight: Font.Weight? = nil) -> some View {
        Text(text).font(weight.map { style.font.weight($0) } ?? style.font).tracking(style.tracking)
            .foregroundStyle(colors.secondTextOnLight).lineLimit(1)
    }

    // MARK: Route

    private var route: some View {
        let route = reading?.route
        var first = (text: reading?.link as String?, state: RouteLink.State.whole)
        var second = (text: nil as String?, state: RouteLink.State.waiting)
        switch route {
        case .online(let delay): second = (delay.map { "\(Int($0.rounded())) ms" } ?? "Online", .whole)
        case .checking: second = ("Checking", .waiting)
        case .noInternet: second = ("No answer", .broken)
        case .notConnected: first = ("Offline", .broken)
        case .wifiOff: first = ("Wi-Fi off", .broken)
        case nil: first = (nil, .waiting)
        }
        let hasRouter = route != .notConnected && route != .wifiOff
        return ZStack(alignment: .topLeading) {
            name("This Mac", 48)
            RouteLink(text: first.text, state: first.state, width: 106).at(CGRect(x: 83, y: 304, width: 106, height: 20), .center)
            // A network without a name is reached all the same.
            name(hasRouter ? reading?.networkName ?? "Router" : "No network", 210)
            RouteLink(text: second.text, state: second.state, width: 117).at(CGRect(x: 233, y: 304, width: 117, height: 20), .center)
            name("Internet", 372)
        }
    }

    /// Centred below its object. The middle one has room for a long name.
    private func name(_ text: String, _ middle: CGFloat) -> some View {
        let width: CGFloat = middle == 210 ? 200 : 90
        return Text(text).style(Cutaway.Typography.smallStrong).foregroundStyle(colors.text).lineLimit(1).truncationMode(.middle)
            .at(CGRect(x: middle - width / 2, y: 338, width: width, height: 16), .center)
    }
}

/// The dotted way between two objects, with its reading in a frosted pill.
private struct RouteLink: View {
    enum State { case whole, waiting, broken }
    let text: String?
    let state: State

    let width: CGFloat

    var body: some View {
        let colors = Cutaway.colors(for: NetworkArt.destination)
        // The pill has a whole width and place, so its edge stays sharp.
        let pill = text.map { min(width, Self.width($0) + (state == .broken ? 15 : 0) + 16) }
        let left = pill.map { ((width - $0) / 2).rounded(.down) } ?? 0
        // Broken: faint, and with a hole beside the pill.
        let gap: CGFloat = state == .broken ? 9 : 5
        let color = state == .whole ? colors.accent : colors.text.opacity(0.3)
        ZStack(alignment: .topLeading) {
            if let text, let pill {
                DottedWay().fill(color).at(CGRect(x: 0, y: 8, width: max(0, left - gap), height: 4))
                HStack(spacing: 3) {
                    if state == .broken {
                        PartIcon.cross.view(size: 12, lineWidth: 3.4).foregroundStyle(NetworkPicture.color(CutawayPalette.attention))
                    }
                    Text(text).style(Cutaway.Typography.smallest).foregroundStyle(colors.text).lineLimit(1).fixedSize()
                }
                .frame(width: pill, height: 20)
                .background { FrostedPill(colors: colors) }
                .offset(x: left)
                DottedWay().fill(color).at(CGRect(x: left + pill + gap, y: 8, width: max(0, width - left - pill - gap), height: 4))
            } else {
                DottedWay().fill(color).at(CGRect(x: 0, y: 8, width: width, height: 4))
            }
        }
        .frame(width: width, height: 20, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.map { state == .broken ? "Broken: \($0)" : $0 } ?? "No reading")
    }

    private static func width(_ text: String) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: Cutaway.Typography.smallest.size, weight: .medium)
        return (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }
}

/// Whole dots 6 pt apart that fill the width evenly (`background-repeat: round`).
private struct DottedWay: Shape {
    func path(in rect: CGRect) -> Path {
        let count = max(1, Int((rect.width / 6).rounded())), step = rect.width / CGFloat(count), radius: CGFloat = 1.3
        return Path { path in
            for index in 0..<count {
                path.addEllipse(in: CGRect(x: rect.minX + (CGFloat(index) + 0.5) * step - radius, y: rect.midY - radius, width: 2 * radius, height: 2 * radius))
            }
        }
    }
}

/// A card as low as a line of text. It has no shadow there on the boards either.
private struct FrostedPill: View {
    let colors: Cutaway.Colors

    var body: some View {
        Capsule().fill(colors.card)
            .overlay(Capsule().strokeBorder(colors.cardEdgeRing, lineWidth: 1))
    }
}
