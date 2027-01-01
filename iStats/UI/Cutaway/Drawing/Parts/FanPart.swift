import Combine
import SwiftUI
import iStatsCore

/// The Fans picture: speed against heat, across the zones Quiet, You can hear them and Loud.
/// Measures are those of the boards `A-Fans` and `A-Fans-Loud` (`fans` in `part3.js`).
struct FanArt: PictureArt {
    static let destination = PanelDestination.category(.fan)
    let layout: FanLayout

    /// The zones lie elsewhere for another fan, but not for another speed.
    var id: String { layout.showsDrawing ? "fans-\(layout.y(share: layout.audible))-\(layout.y(share: layout.loud))" : "fans-headline" }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        guard layout.showsDrawing else { return }
        let text = CutawayPalette.Skin(for: Self.destination, dark: painter.isDark).text.withAlpha(0.3)
        for share in [layout.loud, layout.audible] {
            let line = CGMutablePath()
            line.addLines(between: [CGPoint(x: 22, y: layout.y(share: share)), CGPoint(x: 398, y: layout.y(share: share))])
            painter.stroke(line, text, width: 1, dash: [1, 5], cap: .round)
        }
    }
}

/// The places of the board, closer together on a low screen. There the scale of the heat goes first: the line below
/// says how hot it is.
struct FanLayout: Hashable {
    let height: CGFloat
    let showsDrawing: Bool
    let isCompact: Bool
    /// Where the second and third zone begin, 0 at the bottom and 1 at the top.
    let audible: Double
    let loud: Double

    /// - Parameter plot: Nil without a reading: then the usual zones.
    init(_ stage: PictureStage, _ plot: FanPlot?) {
        height = stage.height
        showsDrawing = stage.showsDrawing
        isCompact = stage.height < 300
        let plot = plot ?? FanPlot(curve: FanCurve(), fans: [], since: .distantPast)
        audible = plot.height(rpm: plot.audible)
        loud = plot.height(rpm: plot.loud)
    }

    static let left: CGFloat = 20, width: CGFloat = 380
    var top: CGFloat { isCompact ? 122 : 130 }
    var bottom: CGFloat { height - (isCompact ? 36 : 62) }
    var plot: CGRect { CGRect(x: Self.left, y: top, width: Self.width, height: bottom - top) }

    /// A fan at rest is a little above the end of the scale, so that its marker does not cover the numbers below.
    func y(share: Double) -> CGFloat { min(bottom - 10, bottom - share * (bottom - top)) }
    static func x(_ celsius: Double) -> CGFloat {
        left + (celsius - FanPlot.axis.lowerBound) / (FanPlot.axis.upperBound - FanPlot.axis.lowerBound) * width
    }
    static func celsius(atX x: CGFloat) -> Double {
        let share = min(1, max(0, x / width))
        return FanPlot.axis.lowerBound + share * (FanPlot.axis.upperBound - FanPlot.axis.lowerBound)
    }

    /// The names of the zones, each below the line where the zone ends. They never touch.
    func zone(_ zone: FanNoiseZone) -> CGRect {
        // A low picture or a fan with a small range has little room: no name may lie on another, or on the headline above.
        let step: CGFloat = 15, highest = top + 7
        let quiet = max(min(y(share: audible) + 5, bottom - 13), highest + step)
        let heard = max(highest, min(y(share: loud) + 5, quiet - step)), loudest = min(top + 5, heard - step)
        let y = zone == .quiet ? quiet : zone == .audible ? heard : loudest
        return CGRect(x: 22, y: y, width: 376, height: 16)
    }
    /// Whether the white disc of the marker lies on a text.
    static func isCovered(_ text: CGRect, by marker: CGPoint?) -> Bool {
        marker.map { text.insetBy(dx: -9.5, dy: -6.5).contains($0) } ?? false
    }
    /// The place of a zone's name or limit: where the board has it, or the nearest one the curve does not run through. Nil
    /// if there is none.
    func free(_ zone: FanNoiseZone, width: CGFloat, isLeading: Bool, plot: FanPlot?) -> CGRect? {
        let row = self.zone(zone), width = width.rounded(.up) + 1
        let end = zone == .quiet ? audible : loud
        var rows = [row.minY]
        // Above the line of its zone, if that is not where another name stands.
        let above = y(share: end) - 19
        if !isLeading, zone != .loud, FanNoiseZone.allCases.allSatisfy({ $0 == zone || abs(self.zone($0).minY - above) >= 15 }) { rows.append(above) }
        for y in rows {
            for step in 0..<(isLeading ? 1 : 5) {
                let x = isLeading ? row.minX : row.maxX - width - CGFloat(step) * 50
                let place = CGRect(x: x, y: y, width: width, height: 16)
                if !isCrossed(place, by: plot) { return place }
            }
        }
        return nil
    }
    /// Whether the curve, or its glow, lies on a text.
    private func isCrossed(_ text: CGRect, by plot: FanPlot?) -> Bool {
        guard let plot, !plot.line.isEmpty else { return false }
        let heights = stride(from: text.minX - 6, through: text.maxX + 6, by: 3).compactMap { x in
            plot.speed(at: FanPlot.axis.lowerBound + Double((x - Self.left) / Self.width) * (FanPlot.axis.upperBound - FanPlot.axis.lowerBound))
                .map { y(share: plot.height(rpm: $0.rpm)) }
        }
        guard let highest = heights.min(), let lowest = heights.max() else { return false }
        return lowest > text.minY - 4 && highest < text.maxY + 4
    }
    var axis: CGRect { CGRect(x: 0, y: height - 56, width: 420, height: 16) }
    var words: CGRect { CGRect(x: 22, y: height - 31, width: 376, height: 24) }
    /// Where pointing counts, with a little room around the plot.
    var pointing: CGRect { plot.insetBy(dx: 0, dy: -6) }
    /// Of the live layers, with room for the marker and the glow.
    var live: CGRect { CGRect(x: 0, y: 108, width: 420, height: bottom + 8 - 108) }
}

// MARK: - Reading

/// What the Fans picture shows. Two equal readings draw nothing.
struct FanPictureReading: Equatable {
    /// In the order of the Mac. The headline shows the fastest.
    let fans: [FanReading]
    /// The hottest reading of this moment, which the curve is learned from too.
    let celsius: Double?
    let plot: FanPlot
    let sentence: Sentence

    struct Sentence: Equatable {
        let first: String
        /// The rest of it, the first one that fits.
        var second: [String] = []
        let spoken: String
    }

    /// The stretch of the line that glows.
    static let used: TimeInterval = 3_600

    /// - Parameter sentence: Such as "Loud, after 6 hot" and "minutes of Xcode.", if the panel knows why. Left out,
    ///   the speed is compared with the usual one at this heat.
    init(_ sample: FanSample, celsius: Double?, curve: FanCurve, now: Date, sentence: (first: String, second: String)? = nil) {
        self.init(
            sample, celsius: celsius, plot: FanPlot(curve: curve, fans: sample.fans, since: now.addingTimeInterval(-Self.used)),
            usual: celsius.flatMap { curve.speed(at: $0) }, sentence: sentence)
    }

    init(_ sample: FanSample, celsius: Double?, plot: FanPlot, usual: FanCurve.Speed?, sentence: (first: String, second: String)? = nil) {
        fans = sample.fans
        self.celsius = celsius.flatMap { $0.isFinite ? $0 : nil }
        self.plot = plot
        if let sentence {
            // A long name of an app does not fit there.
            self.sentence = Sentence(first: sentence.first, second: [sentence.second, "minutes of work."], spoken: "\(sentence.first) \(sentence.second)")
        } else {
            // With the zones of the picture. Two fans can have slightly different ranges, and then it could say "Quiet"
            // above a picture that says "You can hear them".
            let range = plot.range.map { (Int($0.lowerBound), Int($0.upperBound)) }
            let judged = range.map { range in FanSample(fans: sample.fans.map { FanReading(name: $0.name, rpm: $0.rpm, minRPM: range.0, maxRPM: range.1) }) } ?? sample
            var text = PanelSentences.fans(judged, usual: usual) ?? ""
            if self.celsius == nil, plot.isLearned, let end = text.range(of: ". ") { text = text[..<end.upperBound] + "The heat is not known." }
            self.sentence = Self.broken(text, isLearning: !plot.isLearned)
        }
    }

    var fastest: FanReading? { fans.max { $0.rpm < $1.rpm } }
    var zone: FanNoiseZone? { fastest.map { plot.zone(rpm: Double($0.rpm)) } }

    /// The sentence in two lines beside a number of four digits. The first is the loud one.
    static func broken(_ text: String, isLearning: Bool) -> Sentence {
        func cut(after words: String) -> (String, String)? {
            text.range(of: words).map { (String(text[..<$0.upperBound]), text[$0.upperBound...].trimmingCharacters(in: .whitespaces)) }
        }
        if text.contains(". ") {
            // The zone stands below the picture.
            if isLearning { return Sentence(first: "Learning how your", second: ["fans react."], spoken: text) }
            if let (first, rest) = cut(after: ".") { return Sentence(first: first, second: [rest, "No usual speed yet."], spoken: text) }
        }
        for start in ["You can hear them,", "You can hear it,"] {
            if let (first, rest) = cut(after: start) {
                return Sentence(first: first, second: [rest, rest.replacingOccurrences(of: " at this heat", with: "")], spoken: text)
            }
        }
        for middle in [", and normal", ", and faster", ", and slower"] {
            if let (first, rest) = cut(after: middle) { return Sentence(first: first, second: [rest], spoken: text) }
        }
        return Sentence(first: text, spoken: text)
    }

    /// The marker sits on the curve; the number beside it is the real reading. Without a curve it shows the reading.
    func marker(_ layout: FanLayout) -> CGPoint? {
        guard let celsius, let fastest else { return nil }
        let heat = min(FanPlot.axis.upperBound, max(FanPlot.axis.lowerBound, celsius))
        return point(heat, plot.speed(at: heat)?.rpm ?? Double(fastest.rpm), layout)
    }

    func point(_ celsius: Double, _ rpm: Double, _ layout: FanLayout) -> CGPoint {
        CGPoint(x: FanLayout.x(celsius), y: layout.y(share: plot.height(rpm: rpm)))
    }

    /// The line below the picture: "Now, at 58°:", "2,490 RPM", "Quiet".
    struct Words: Equatable {
        let lead: String
        let speed: String
        let zone: String
    }

    func words(pointedAt pointed: Double?, isPaused: Bool, unit: Units.TemperatureUnit) -> Words? {
        if let pointed, plot.isLearned {
            let lead = "If it reaches \(TemperatureReading.degrees(pointed, unit)):"
            guard let speed = plot.speed(at: pointed) else { return Words(lead: lead, speed: "not known yet", zone: "") }
            return Words(
                lead: lead, speed: "about " + Self.rpm((speed.rpm / 50).rounded() * 50) + " RPM", zone: plot.zone(rpm: speed.rpm).title)
        }
        guard let fastest, let zone else { return nil }
        let now = isPaused ? "Last" : "Now"
        return Words(
            lead: celsius.map { "\(now), at \(TemperatureReading.degrees($0, unit)):" } ?? "\(now):",
            speed: Self.rpm(Double(fastest.rpm)) + " RPM", zone: zone == .audible && fans.count == 1 ? "You can hear it" : zone.title)
    }

    /// "2,490", as in the bottom bar and in History whatever the region: all of iStats is in English.
    static func rpm(_ value: Double) -> String { Units.groupedCount(Int(value.rounded())) }
    /// Where a zone begins, without the odd last digits of a share.
    static func limit(_ value: Double) -> String { rpm((value / 50).rounded() * 50) + " RPM" }
}

extension FanPlot {
    /// False while there is too little to draw a line.
    var isLearned: Bool { !line.isEmpty }
}

// MARK: - Live layers

/// The line with its colours, and the stretch that the last hour used. It changes only when something was learned.
struct FanLine: Hashable {
    /// Points of the picture, close enough together to look round.
    private let whole: [CGPoint]
    private let measured: [[CGPoint]]
    private let guessed: [[CGPoint]]
    private let used: [CGPoint]
    private let bottom: CGFloat
    private let top: CGFloat
    private let isPaused: Bool

    /// Nil without a line.
    init?(_ reading: FanPictureReading?, _ layout: FanLayout, isPaused: Bool) {
        guard let reading, let first = reading.plot.line.first, let last = reading.plot.line.last else { return nil }
        func points(_ range: ClosedRange<Double>) -> [CGPoint] {
            let count = max(1, Int(((range.upperBound - range.lowerBound) * 2).rounded(.up)))
            return (0...count).compactMap { step in
                let celsius = range.lowerBound + (range.upperBound - range.lowerBound) * Double(step) / Double(count)
                return LiveChartMath.yPosition(atX: celsius, on: reading.plot.line).map { reading.point(celsius, $0, layout) }
            }
        }
        whole = points(first.start.x...last.end.x)
        measured = reading.plot.stretches.filter { !$0.isGuess }.map { points($0.celsius) }
        guessed = reading.plot.stretches.filter(\.isGuess).map { points($0.celsius) }
        used = reading.plot.used.map(points) ?? []
        bottom = layout.bottom
        top = layout.top
        self.isPaused = isPaused
    }

    @MainActor static func draw(_ line: FanLine, with painter: Painter) { painter.dimmed(if: line.isPaused) { line.draw(painter) } }

    private func draw(_ painter: Painter) {
        let colors = CutawayPalette.fanCurve(dark: painter.isDark), x = FanLayout.left...(FanLayout.left + FanLayout.width)
        func path(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            return path
        }
        guard let first = whole.first, let last = whole.last else { return }
        let area = CGMutablePath()
        area.addLines(between: whole + [CGPoint(x: last.x, y: bottom), CGPoint(x: first.x, y: bottom)])
        area.closeSubpath()
        painter.area(
            area, colors, x: x, strength: CutawayPalette.fanAreaFade(dark: painter.isDark), y: top...bottom,
            ends: (first.x > 0 ? first.x : nil, last.x < 420 ? last.x : nil))
        for stretch in measured { painter.line(path(stretch), colors, x: x, width: 2.5, opacity: 0.5) }
        for stretch in guessed { painter.line(path(stretch), colors, x: x, width: 2.5, opacity: 0.5, dash: [1, 6]) }
        if !used.isEmpty { painter.line(path(used), colors, x: x, width: 6, glow: (15, CGFloat(CutawayPalette.fanGlow(dark: painter.isDark)))) }
    }
}

/// The marker, and the heat pointed at.
struct FanMarker: Hashable {
    let marker: CGPoint?
    /// Orange only while the fans are loud. Heat alone is no reason: hot spots on the chip pass 90 degrees on a quiet day.
    let isLoud: Bool
    let pointer: CGPoint?
    let bottom: CGFloat
    let isPaused: Bool

    init(_ reading: FanPictureReading?, _ layout: FanLayout, pointed: Double?, isPaused: Bool) {
        marker = reading?.marker(layout)
        isLoud = reading.map { reading in reading.fastest.map { reading.plot.zone(rpm: Double($0.rpm)) == .loud } ?? false } ?? false
        pointer = pointed.flatMap { celsius in reading.flatMap { reading in reading.plot.speed(at: celsius).map { reading.point(celsius, $0.rpm, layout) } } }
        bottom = layout.bottom
        self.isPaused = isPaused
    }

    @MainActor static func draw(_ marker: FanMarker, with painter: Painter) { painter.dimmed(if: marker.isPaused) { marker.draw(painter) } }

    private func draw(_ painter: Painter) {
        let skin = CutawayPalette.Skin(for: FanArt.destination, dark: painter.isDark)
        if let foot = pointer ?? marker {
            let line = CGMutablePath()
            line.addLines(between: [foot, CGPoint(x: foot.x, y: max(foot.y, bottom))])
            painter.stroke(line, skin.text.withAlpha(0.4), width: 1)
        }
        if let marker {
            painter.dot(at: marker, radius: 18, color: CutawayPalette.fanMarkerHalo(dark: painter.isDark))
            painter.dot(at: CGPoint(x: marker.x, y: marker.y + 2), radius: 10, color: CutawayPalette.fanMarkerShadow)
            painter.dot(at: marker, radius: 9.5, color: PaletteContrast.white)
            painter.dot(at: marker, radius: 4, color: CutawayPalette.fanMarker(isHot: isLoud))
        }
        if let pointer {
            painter.dot(at: pointer, radius: 8.5, color: skin.text)
            painter.dot(at: pointer, radius: 5.5, color: skin.solidCard)
        }
    }
}

/// The heat pointed at, in whole degrees Celsius. It is the pointer of a chart whose axis is heat instead of time.
@MainActor
enum FanPointer {
    static let chart = "fans"
    private static let degrees = stride(from: FanPlot.axis.lowerBound, through: FanPlot.axis.upperBound, by: 1).map { ChartPoint(timestamp: $0, value: 0) }
    private static let longestGap = 2.0

    static func at(_ celsius: Double?) -> ChartScrub {
        let scrub = ChartScrub()
        if let celsius { scrub.change { $0.point(at: celsius, on: chart, points: degrees, longestGap: longestGap) } }
        return scrub
    }

    /// Takes the pointer, the arrow keys and VoiceOver, and shows nothing itself. Before a curve is learned there is
    /// nothing to point at.
    static func target(
        _ scrub: ChartScrub, isLearned: Bool, resting: Double?, size: CGSize, spoken: @escaping (Double?) -> String
    ) -> ChartPointerView.Target {
        let plot = ChartPlot(start: FanPlot.axis.lowerBound, end: FanPlot.axis.upperBound, maximum: 1, rect: CGRect(origin: .zero, size: size))
        // The arrow keys go on from the heat of now.
        let resting = resting.map { min(FanPlot.axis.upperBound, max(FanPlot.axis.lowerBound, $0.rounded())) }
        return .init(
            chart: chart, plot: plot, points: isLearned ? degrees : [], longestGap: longestGap, resting: isLearned ? resting : nil, scrub: scrub,
            destination: FanArt.destination, lineStrength: 0, summary: "Fan speed against heat",
            spoken: { [weak scrub] _ in spoken(scrub?.model.moment) }, spokenStep: 5)
    }
}

/// The marker follows the pointer without SwiftUI, which would update the whole panel at every move.
private struct FanMarkerLayer: NSViewRepresentable {
    let reading: FanPictureReading?
    let layout: FanLayout
    let isPaused: Bool
    let pointer: ChartScrub

    func makeNSView(context: Context) -> FanMarkerView { FanMarkerView() }
    func updateNSView(_ view: FanMarkerView, context: Context) {
        let isDark = context.environment.colorScheme == .dark, scale = context.environment.displayScale, area = layout.live
        view.follow(pointer) { [reading, layout, isPaused] image, pointed in
            let marker = FanMarker(reading, layout, pointed: pointed, isPaused: isPaused)
            image.show(.init(reading: AnyHashable(marker), area: area, isDark: isDark, scale: scale)) { painter in
                painter.context.translateBy(x: -area.minX, y: -area.minY)
                FanMarker.draw(marker, with: painter)
            }
        }
    }
}

final class FanMarkerView: NSView {
    private let image = PictureLiveView()
    private weak var pointer: ChartScrub?
    private var following: AnyCancellable?
    private var show: (PictureLiveView, Double?) -> Void = { _, _ in }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        image.autoresizingMask = [.width, .height]
        addSubview(image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func follow(_ pointer: ChartScrub, show: @escaping (PictureLiveView, Double?) -> Void) {
        self.show = show
        if pointer !== self.pointer {
            self.pointer = pointer
            following = pointer.$model.dropFirst().sink { [weak self] model in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.show(self.image, model.moment)
                }
            }
        }
        show(image, pointer.model.moment)
    }
}

// MARK: - Picture

struct FanPicture: View {
    /// Nil until the first reading. A Mac without fans has `FanlessPicture`.
    let reading: FanPictureReading?
    var unit = Units.TemperatureUnit.celsius
    var stage = PictureStage.full(FanArt.destination)
    /// The heat pointed at (`FanPointer`). Not watched.
    let pointer: ChartScrub
    var cache: PictureCache = .shared

    private let colors = Cutaway.colors(for: FanArt.destination)

    var body: some View {
        let reading = stage.showsReading ? reading : nil, layout = FanLayout(stage, reading?.plot), isPaused = stage.moment == .paused
        LayeredPicture(art: FanArt(layout: layout), size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                headline(reading).accessibilitySortPriority(9)
                if stage.showsDrawing {
                    // Under the soft area, as on the board.
                    zones(layout, reading)
                    if let line = FanLine(reading, layout, isPaused: isPaused) {
                        PictureLiveLayer(reading: line, area: layout.live, draw: FanLine.draw).place(layout.live).accessibilityHidden(true)
                    }
                    if !layout.isCompact { axis(layout) }
                    FanMarkerLayer(reading: reading, layout: layout, isPaused: isPaused, pointer: pointer).place(layout.live).accessibilityHidden(true)
                    if let reading { line(reading, isPaused: isPaused).place(layout.words) }
                    if let reading { surface(reading, layout, isPaused: isPaused) }
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder
    private func headline(_ reading: FanPictureReading?) -> some View {
        let number = reading?.fastest.map { FanPictureReading.rpm(Double($0.rpm)) }
        let spoken = number.map { "\(reading?.fans.count == 1 ? "Fan" : "Fastest fan"), \($0) RPM" }
        let picture = PictureHeadline(
            stage: stage, number: number, unit: "RPM", sentence: reading?.sentence.first, spokenValue: spoken, details: reading?.sentence.second)
        if stage.moment == .live, let spoken, let reading {
            // The two lines are one sentence.
            picture.accessibilityLabel("\(spoken). \(reading.sentence.spoken)")
        } else { picture }
    }

    private func zones(_ layout: FanLayout, _ reading: FanPictureReading?) -> some View {
        ForEach([FanNoiseZone.loud, .audible, .quiet], id: \.self) { zone in
            let marker = reading?.marker(layout)
            ZStack(alignment: .topLeading) {
                let name = layout.free(zone, width: Cutaway.Typography.smallMedium.width(of: zone.title), isLeading: true, plot: reading?.plot)
                Text(zone.title).cutaway(Cutaway.Typography.smallMedium).foregroundStyle(colors.secondTextOnLight).fixedSize()
                    // Fast fans on a cool Mac: the disc lies on the name, and the line below the picture says the zone.
                    .opacity(name.map { FanLayout.isCovered($0, by: marker) } ?? true ? 0 : 1)
                    .place(name ?? layout.zone(zone))
                // Without a reading nobody knows what these fans can do.
                if let limit = reading.flatMap({ zone == .quiet ? $0.plot.audible : zone == .audible ? $0.plot.loud : nil }) {
                    let text = FanPictureReading.limit(limit)
                    if let place = layout.free(zone, width: Cutaway.Typography.smallNumber.width(of: text), isLeading: false, plot: reading?.plot),
                       !FanLayout.isCovered(place, by: marker) {
                        Text(text).cutaway(Cutaway.Typography.smallNumber).foregroundStyle(colors.text).fixedSize().place(place, alignment: .topTrailing)
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    static let ticks = [40.0, 55, 70, 85]
    /// The end of the axis says which heat it is: that of the hottest sensor, whatever part it belongs to.
    static func axisEnd(_ unit: Units.TemperatureUnit) -> String { TemperatureReading.degrees(FanPlot.axis.upperBound, unit) + " peak" }

    private func axis(_ layout: FanLayout) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.ticks, id: \.self) { celsius in
                Text(TemperatureReading.degrees(celsius, unit)).place(CGRect(x: FanLayout.x(celsius) - 30, y: 0, width: 60, height: 16), alignment: .center)
            }
            Text(Self.axisEnd(unit)).place(CGRect(x: 298, y: 0, width: 100, height: 16), alignment: .trailing)
        }
        .font(Cutaway.Typography.small.font)
        .foregroundStyle(colors.secondTextOnLight)
        .lineLimit(1)
        .place(layout.axis)
        .accessibilityHidden(true)
    }

    private func line(_ reading: FanPictureReading, isPaused: Bool) -> some View {
        let unit = unit
        func words(_ pointed: Double?) -> FanPictureReading.Words? { reading.words(pointedAt: pointed, isPaused: isPaused, unit: unit) }
        return HStack(spacing: 6) {
            ChartNumbers(
                destination: FanArt.destination, spacing: 6,
                parts: { pointed in
                    words(pointed).map {
                        [.init(text: $0.lead, style: Cutaway.Typography.body, isQuiet: true), .init(text: $0.speed, style: Cutaway.Typography.appValue, isQuiet: false)]
                    } ?? []
                }, scrub: pointer, isOnLight: true)
            ChartNumbers(
                destination: FanArt.destination, spacing: 0,
                parts: { pointed in words(pointed).map { [.init(text: $0.zone, style: Cutaway.Typography.bodyStrong, isQuiet: false)] } ?? [] },
                scrub: pointer, isTrailing: true, isOnLight: true)
                .frame(width: 130)
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }

    /// Takes the pointer. For VoiceOver it is one element that can be moved up and down the scale.
    private func surface(_ reading: FanPictureReading, _ layout: FanLayout, isPaused: Bool) -> some View {
        let unit = unit
        return ChartPointerSurface(target: FanPointer.target(
            pointer, isLearned: reading.plot.isLearned, resting: reading.celsius, size: layout.pointing.size
        ) { pointed in
            reading.words(pointedAt: pointed, isPaused: isPaused, unit: unit)
                .map { [$0.lead.replacingOccurrences(of: "°:", with: " degrees,"), $0.speed + ".", $0.zone].joined(separator: " ") } ?? "No reading"
        })
        .place(layout.pointing)
        .accessibilitySortPriority(8)
    }
}

// MARK: - One ring per fan

/// Every fan with its speed and a ring for the share of its range (`card` in `part3.js`). It lies below the tabs.
struct FanCards: View {
    let fans: [FanReading]
    var isPaused = false

    private let colors = Cutaway.colors(for: FanArt.destination)

    static let gap: CGFloat = 8
    static let cardHeight: CGFloat = 82
    static func height(count: Int) -> CGFloat { count == 0 ? 0 : CGFloat((count + 1) / 2) * (cardHeight + gap) - gap }

    /// Two beside each other. The last one of an odd number has the whole width.
    static func frame(_ index: Int, of count: Int) -> CGRect {
        let whole = Cutaway.Size.panelWidth - 2 * Cutaway.Space.cardInset, isAlone = index == count - 1 && index % 2 == 0
        let width = isAlone ? whole : (whole - gap) / 2
        return CGRect(x: index % 2 == 0 ? 0 : width + gap, y: CGFloat(index / 2) * (cardHeight + gap), width: width, height: cardHeight)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(fans.enumerated()), id: \.offset) { index, fan in
                card(fan).place(Self.frame(index, of: fans.count))
            }
        }
        .frame(width: Cutaway.Size.panelWidth - 2 * Cutaway.Space.cardInset, height: Self.height(count: fans.count), alignment: .topLeading)
    }

    private func card(_ fan: FanReading) -> some View {
        let share = FanGauge.share(fan), speed = FanPictureReading.rpm(Double(fan.rpm))
        return ZStack(alignment: .topLeading) {
            CardGround(destination: FanArt.destination, radius: Cutaway.Radius.card)
            PictureLiveLayer(reading: FanGauge(fan, isPaused: isPaused), area: FanGauge.area, draw: FanGauge.draw).place(CGRect(x: 13, y: 11, width: 60, height: 60))
            VStack(alignment: .leading, spacing: 0) {
                Text(PanelSentences.sentenceCased(fan.name)).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard).frame(height: 16)
                Text(speed).cutaway(Cutaway.Typography.cardNumber).foregroundStyle(isPaused ? colors.secondTextOnCard : colors.text).frame(height: 23)
                Text(FanGauge.words(fan)).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard).frame(height: 16)
            }
            .lineLimit(1)
            .padding(EdgeInsets(top: 13.5, leading: 85, bottom: 0, trailing: 10))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(PanelSentences.sentenceCased(fan.name)), \(speed) RPM, \(share == nil && fan.rpm > 0 ? "range unknown" : FanGauge.words(fan))")
    }
}

/// The fan of a card with its ring. The blades stand still (design.md §3).
struct FanGauge: Hashable {
    /// Whole percent of the range, so that a speed that hardly changes draws nothing.
    let percent: Int?
    let isLoud: Bool
    let isPaused: Bool

    static let area = CGRect(x: 0, y: 0, width: 60, height: 60)

    init(_ fan: FanReading, isPaused: Bool) {
        percent = Self.share(fan)
        isLoud = FanNoiseZone(rpm: Double(fan.rpm), minRPM: fan.minRPM, maxRPM: fan.maxRPM) == .loud
        self.isPaused = isPaused
    }

    /// Nil without a known range.
    static func share(_ fan: FanReading) -> Int? {
        guard let low = fan.minRPM, let high = fan.maxRPM, high > low else { return nil }
        return Int((min(1, max(0, Double(fan.rpm - low) / Double(high - low))) * 100).rounded())
    }

    static func words(_ fan: FanReading) -> String {
        if fan.rpm == 0 { return "Standing still" }
        return share(fan).map { "\($0)% of range" } ?? "Range unknown"
    }

    @MainActor static func draw(_ gauge: FanGauge, with painter: Painter) { gauge.draw(painter) }

    private func draw(_ painter: Painter) {
        let ring = CutawayPalette.FanRing(isLoud: isLoud, dark: painter.isDark), center = CGPoint(x: 30, y: 30)
        /// Three quarters of a circle, open at the bottom.
        func arc(_ share: Double) -> CGPath {
            let path = CGMutablePath()
            path.addArc(center: center, radius: 28, startAngle: .pi * 0.75, endAngle: .pi * (0.75 + 1.5 * share), clockwise: false)
            return path
        }
        painter.stroke(arc(1), ring.track, width: 3, cap: .round)
        painter.dimmed(if: isPaused) {
            if let percent, percent > 0 { painter.stroke(arc(Double(percent) / 100), ring.color, width: 3, cap: .round) }
            painter.fan(DrawingFan(center.x, center.y, 22.5, blades: 13), ring: ring)
        }
    }
}

// MARK: - Gallery

#if DEBUG
extension FanPictureReading {

    /// The curve of the boards (`cv` in `part3.js`).
    private static func boardSpeed(_ celsius: Double) -> Double { 1350 + 4550 / (1 + exp(-(celsius - 70) / 10)) }

    /// The boards have the zones of a fan without a known range, but the top of this one.
    static func board(isLoud: Bool, sentence: (String, String)? = nil) -> FanPictureReading {
        let fans = boardFans(isLoud: isLoud), celsius = isLoud ? 84.0 : 58
        let points = stride(from: 25.0, through: 105, by: 2).map { FanCurve.Point(celsius: $0, rpm: boardSpeed($0), isGuess: false) }
        let plot = FanPlot(
            points: points, used: isLoud ? 52...87 : 44...65, range: 1350...5900, limits: (3000, 4500), fastest: Double(fans[1].rpm))
        return FanPictureReading(
            FanSample(fans: fans), celsius: celsius, plot: plot, usual: plot.speed(at: celsius),
            sentence: isLoud ? ("Loud, after 6 hot", "minutes of Xcode.") : nil)
    }

    static func boardFans(isLoud: Bool) -> [FanReading] {
        [FanReading(name: "Left fan", rpm: isLoud ? 4950 : 2310, minRPM: 1350, maxRPM: 5900),
         FanReading(name: "Right fan", rpm: isLoud ? 5120 : 2490, minRPM: 1350, maxRPM: 5900)]
    }

    static func fan(_ name: String, _ rpm: Int, _ range: ClosedRange<Int>? = 1200...7200) -> FanReading {
        FanReading(name: name, rpm: rpm, minRPM: range?.lowerBound, maxRPM: range?.upperBound)
    }

    /// What `FanCurve` makes of a Mac that was between these temperatures, the last hour in the second range.
    static func learned(
        _ fans: [FanReading], at celsius: Double?, seen: ClosedRange<Double>?, used: ClosedRange<Double>? = nil, speed: (Double) -> Double = { 1200 + 6000 / (1 + exp(-($0 - 72) / 9)) }
    ) -> FanPictureReading {
        var curve = FanCurve()
        let now = BoardMoment.now
        if let seen { for heat in stride(from: seen.lowerBound, through: seen.upperBound, by: 1) { curve.record(celsius: heat, rpm: speed(heat), at: now.addingTimeInterval(-7200)) } }
        if let used { for heat in stride(from: used.lowerBound, through: used.upperBound, by: 1) { curve.record(celsius: heat, rpm: speed(heat), at: now.addingTimeInterval(-600)) } }
        return FanPictureReading(FanSample(fans: fans), celsius: celsius, curve: curve, now: now)
    }
}

extension GalleryPart {
    static let fans: GalleryPart = {
        typealias Reading = FanPictureReading
        let full = PictureStage.full(FanArt.destination), pair = [Reading.fan("Left Fan", 2050), Reading.fan("Right Fan", 2210)]
        func percent(_ percent: Int) -> Reading {
            let rpm = 1200 + 60 * percent
            return .learned([Reading.fan("Left Fan", rpm - (percent > 0 ? 40 : 0)), Reading.fan("Right Fan", rpm)], at: 30 + Double(percent) * 0.7, seen: 30...100, used: 40...62)
        }
        var headline = full
        headline.showsDrawing = false
        return GalleryPart(
            name: "fans", destination: FanArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                fanCase("board", .board(isLoud: false), full), fanCase("loud", .board(isLoud: true), full, board: "A-Fans-Loud"),
                fanCase("pointed", .board(isLoud: false), full, pointed: 75),
                fanCase("0", percent(0), full), fanCase("50", percent(50), full), fanCase("100", percent(100), full),
                fanCase("one-fan", .learned([Reading.fan("Fan", 3400)], at: 70, seen: 40...88, used: 55...74), full),
                fanCase("no-range", .learned([Reading.fan("Fan 1", 2400, nil), Reading.fan("Fan 2", 2200, nil)], at: 61, seen: 42...78, used: 50...66), full),
                fanCase("learning", .learned(pair, at: 58, seen: 56...59), full),
                fanCase("stopped", .learned([Reading.fan("Left Fan", 0), Reading.fan("Right Fan", 0)], at: 41, seen: 36...84, used: 38...50, speed: { $0 < 60 ? 0 : 1200 + ($0 - 60) * 120 }), full),
                fanCase("no-heat", .learned(pair, at: nil, seen: 40...90, used: 52...64), full),
                fanCase("fahrenheit", .board(isLoud: false), full, unit: .fahrenheit),
                fanCase("paused", .board(isLoud: false), full.with(.paused)), fanCase("first", nil, full.with(.first)),
                fanCase("missing", nil, full.with(.missing("No fan reading. macOS is not reporting it right now."))),
                fanCase("headline", .board(isLoud: false), headline),
                fanCase("low", .board(isLoud: false), full.low(0.5)), fanCase("low-loud", .board(isLoud: true), full.low(0.5), board: "A-Fans-Loud"),
                fanCase("low-80", .board(isLoud: true), full.low(0.8), board: "A-Fans-Loud"),
            ])
    }()

    private static func fanCase(
        _ name: String, _ reading: FanPictureReading?, _ stage: PictureStage, pointed: Double? = nil, unit: Units.TemperatureUnit = .celsius, board: String = "A-Fans"
    ) -> GalleryCase {
        let layout = FanLayout(stage, reading?.plot), art = FanArt(layout: layout), isPaused = stage.moment == .paused
        let line = FanLine(reading, layout, isPaused: isPaused), marker = FanMarker(reading, layout, pointed: pointed, isPaused: isPaused)
        return GalleryCase(
            name: name, board: board,
            picture: {
                AnyView(FanPicture(reading: reading, unit: unit, stage: stage, pointer: FanPointer.at(pointed), cache: $0)
                    .onPanelLight(stage, $0))
            },
            ground: { painter in
                art.drawBack(painter)
                guard stage.showsDrawing else { return }
                // As their images do, the layers end at their edge.
                painter.within(CGPath(rect: layout.live, transform: nil)) {
                    if let line { FanLine.draw(line, with: painter) }
                    FanMarker.draw(marker, with: painter)
                }
            },
            fixed: art.drawBack, places: [layout.live], texts: fanTexts(reading, layout, stage, pointed, unit))
    }

    private static func fanTexts(_ reading: FanPictureReading?, _ layout: FanLayout, _ stage: PictureStage, _ pointed: Double?, _ unit: Units.TemperatureUnit) -> [GalleryText] {
        typealias Style = Cutaway.Typography
        var texts = GalleryText.headline(hasReading: reading != nil && stage.moment == .live).map {
            $0.isLarge ? GalleryText(name: $0.name, rect: CGRect(x: 20, y: 56, width: 250, height: 60), color: $0.color, isLarge: true) : $0
        }
        guard stage.showsDrawing else { return texts }
        func add(_ text: GalleryText?) { if let text { texts.append(text) } }
        for zone in FanNoiseZone.allCases {
            let marker = reading?.marker(layout)
            if let place = layout.free(zone, width: Style.smallMedium.width(of: zone.title), isLeading: true, plot: reading?.plot), !FanLayout.isCovered(place, by: marker) {
                add(.written("zone \(zone.title)", zone.title, Style.smallMedium, in: place, color: \.secondTextOnLight))
            }
            guard let plot = reading?.plot, zone != .loud else { continue }
            let limit = FanPictureReading.limit(zone == .quiet ? plot.audible : plot.loud)
            if let place = layout.free(zone, width: Style.smallNumber.width(of: limit), isLeading: false, plot: plot), !FanLayout.isCovered(place, by: marker) {
                add(.written("limit of \(zone.title)", limit, Style.smallNumber, in: place, .trailing))
            }
        }
        if !layout.isCompact {
            for celsius in FanPicture.ticks {
                add(.written("axis", TemperatureReading.degrees(celsius, unit), Style.small, in: CGRect(x: FanLayout.x(celsius) - 30, y: layout.axis.minY, width: 60, height: 16), .center, color: \.secondTextOnLight))
            }
            add(.written("axis end", FanPicture.axisEnd(unit), Style.small, in: CGRect(x: 298, y: layout.axis.minY, width: 100, height: 16), .trailing, color: \.secondTextOnLight))
        }
        if let words = reading?.words(pointedAt: pointed, isPaused: stage.moment == .paused, unit: unit) {
            let lead = Style.body.width(of: words.lead), line = layout.words
            add(.written("lead", words.lead, Style.body, in: line, color: \.secondTextOnLight))
            add(.written("speed", words.speed, Style.appValue, in: CGRect(x: line.minX + lead + 5, y: line.minY, width: 180, height: line.height)))
            add(.written("zone now", words.zone, Style.bodyStrong, in: line, .trailing))
        }
        return texts
    }

    /// The cards that lie below the tabs, at their place on the board and with the headline above them.
    static let fanCards: GalleryPart = {
        typealias Reading = FanPictureReading
        func percent(_ percent: Int) -> [FanReading] { [Reading.fan("Left Fan", 1200 + 60 * percent), Reading.fan("Right Fan", 1200 + 60 * min(100, percent + 7))] }
        return GalleryPart(
            name: "fan-cards", destination: FanArt.destination, size: CGSize(width: 420, height: 610),
            cases: [
                cardsCase("board", Reading.boardFans(isLoud: false)), cardsCase("loud", Reading.boardFans(isLoud: true), board: "A-Fans-Loud"),
                cardsCase("0", percent(0)), cardsCase("50", percent(50)), cardsCase("100", percent(100)),
                cardsCase("one", [Reading.fan("Fan", 3400)]), cardsCase("three", [Reading.fan("Fan 1", 3400), Reading.fan("Fan 2", 0), Reading.fan("Fan 3", 6900)]),
                cardsCase("no-range", [Reading.fan("Fan 1", 2400, nil), Reading.fan("Fan 2", 5200, nil)]),
                cardsCase("paused", Reading.boardFans(isLoud: false), isPaused: true), cardsCase("missing", []),
            ])
    }()

    private static func cardsCase(_ name: String, _ fans: [FanReading], isPaused: Bool = false, board: String = "A-Fans") -> GalleryCase {
        let stage = PictureStage.full(FanArt.destination).with(fans.isEmpty ? .missing("No fan reading. macOS is not reporting it right now.") : isPaused ? .paused : .live)
        let light = PanelLightArt(destination: FanArt.destination), origin = CGPoint(x: 14, y: 432)
        let number = fans.map(\.rpm).max().map { FanPictureReading.rpm(Double($0)) }
        let frames = fans.indices.map { FanCards.frame($0, of: fans.count).offsetBy(dx: origin.x, dy: origin.y) }
        func cards(_ painter: Painter) {
            light.drawBack(painter)
            for frame in frames { painter.card(frame, radius: Cutaway.Radius.card, of: FanArt.destination) }
        }
        typealias Style = Cutaway.Typography
        var texts = GalleryText.headline(hasReading: stage.moment == .live).map {
            $0.isLarge ? GalleryText(name: $0.name, rect: CGRect(x: 20, y: 56, width: 250, height: 60), color: $0.color, isLarge: true) : $0
        }
        for (fan, frame) in zip(fans, frames) {
            func line(_ y: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x: frame.minX + 85, y: frame.minY + y, width: 104, height: height) }
            texts += [
                .written("name of a fan", fan.name, Style.small, in: line(13.5, 16), color: \.secondTextOnCard),
                .written("speed of a fan", FanPictureReading.rpm(Double(fan.rpm)), Style.cardNumber, in: line(29.5, 23), color: isPaused ? \.secondTextOnCard : \.text),
                .written("share of a fan", FanGauge.words(fan), Style.small, in: line(52.5, 16), color: \.secondTextOnCard),
            ].compactMap { $0 }
        }
        return GalleryCase(
            name: name, board: board,
            picture: { cache in
                AnyView(LayeredPicture(art: light, size: PanelLightArt.size, ground: .clear, cache: cache) {
                    ZStack(alignment: .topLeading) {
                        PictureHeadline(stage: stage, number: number, unit: "RPM", sentence: "One ring per fan.", spokenValue: number)
                        FanCards(fans: fans, isPaused: isPaused).offset(x: origin.x, y: origin.y)
                    }
                    .frame(width: PanelLightArt.size.width, height: PanelLightArt.size.height, alignment: .topLeading)
                })
            },
            ground: { painter in
                cards(painter)
                for (fan, frame) in zip(fans, frames) {
                    painter.context.saveGState()
                    painter.context.translateBy(x: frame.minX + 13, y: frame.minY + 11)
                    FanGauge.draw(FanGauge(fan, isPaused: isPaused), with: painter)
                    painter.context.restoreGState()
                }
            },
            fixed: cards, places: fans.isEmpty ? [CGRect(origin: origin, size: .zero)] : frames.map { CGRect(x: $0.minX + 13, y: $0.minY + 11, width: 60, height: 60) },
            texts: texts)
    }
}
#endif
