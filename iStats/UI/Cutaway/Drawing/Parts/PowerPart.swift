import SwiftUI
import iStatsCore

/// The Power picture of a Mac without a battery: what the whole Mac uses, by part, now and over the last hour.
/// Measures are those of the board `A-Power` (`part5.js`), which is the same for a Mac mini, a Mac Studio and an iMac.
struct PowerArt: PictureArt {
    static let destination = PanelDestination.category(.power)
    let layout: PowerLayout
    let showsDrawing: Bool

    var id: String { showsDrawing ? "power" : "power-headline" }

    init(stage: PictureStage) {
        layout = PowerLayout(stage)
        showsDrawing = stage.showsDrawing
    }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        guard showsDrawing else { return }
        for part in PowerPart.allCases {
            painter.card(layout.card(part), radius: layout.cardRadius, of: Self.destination)
        }
        painter.card(layout.chart, radius: layout.chartRadius, of: Self.destination)
    }
}

/// In the order of the board, which is also that of the layers from the bottom.
enum PowerPart: Int, CaseIterable, Hashable, Sendable {
    case cpu, gpu, rest

    var title: String { self == .cpu ? "CPU" : self == .gpu ? "GPU" : "The rest" }

    func watts(_ shares: PowerShares) -> Double? {
        switch self {
        case .cpu: return shares.cpuWatts
        case .gpu: return shares.gpuWatts
        case .rest: return shares.restWatts
        }
    }
}

/// The places of the board. On a low screen the cards lose their margins first, then the chart its height.
struct PowerLayout: Hashable {
    let height: CGFloat
    let isCompact: Bool

    init(_ stage: PictureStage) {
        height = stage.height
        isCompact = stage.height < 300
    }

    var cardRadius: CGFloat { isCompact ? 18 : 22 }
    func card(_ part: PowerPart) -> CGRect {
        let width = (392 - 2 * CGFloat(8)) / 3
        return CGRect(x: 14 + CGFloat(part.rawValue) * (width + 8), y: isCompact ? 121 : 124, width: width, height: isCompact ? 46 : 62)
    }
    var chart: CGRect {
        let top = card(.cpu).maxY + (isCompact ? 6 : 8)
        return CGRect(x: 14, y: top, width: 392, height: height - 28 - top)
    }
    var chartRadius: CGFloat { min(30, chart.height / 2) }
    var margin: CGFloat { isCompact ? 5 : 7 }
    var plot: CGRect { chart.insetBy(dx: margin, dy: margin) }
    var plotRadius: CGFloat { chartRadius - margin }
    var axis: CGRect { CGRect(x: 22, y: height - 22, width: 376, height: 16) }

    /// Where a card's name and number are. The dot takes the first 14 points of the name.
    func name(_ part: PowerPart) -> CGRect {
        let card = card(part)
        return CGRect(x: card.minX + 14, y: card.midY - 20.5, width: card.width - 28, height: 16)
    }
    func number(_ part: PowerPart) -> CGRect {
        let name = name(part)
        return CGRect(x: name.minX, y: name.maxY, width: name.width, height: 25)
    }
    func dot(_ part: PowerPart) -> CGPoint { CGPoint(x: name(part).minX + 4, y: name(part).midY) }
}

// MARK: - Reading

/// What the Power picture shows.
struct PowerReading: Equatable {
    let now: Date
    /// The last hour, oldest first.
    let moments: [PowerMoment]
    let hour: PowerHour
    /// The latest reading of each. A missing one is never 0.
    let current: Values
    /// The lowest and highest today, as far as iStats was running.
    let day: ClosedRange<Double>?

    struct Values: Equatable {
        var total: Double?
        var parts: [PowerPart: Double] = [:]

        init() {}

        /// Without a total nobody knows what the rest is, but CPU and GPU still have their own readings.
        init(total: Double?, cpu: Double?, gpu: Double?) {
            if let shares = PowerShares(total: total, cpu: cpu, gpu: gpu) {
                self.init(shares)
            } else {
                self.init()
                for (part, watts) in [(PowerPart.cpu, cpu), (.gpu, gpu)] {
                    if let watts, watts.isFinite, watts >= 0 { parts[part] = watts }
                }
            }
        }

        init(_ shares: PowerShares) {
            total = shares.totalWatts
            for part in PowerPart.allCases { parts[part] = part.watts(shares) }
        }
    }

    /// With nothing for this long, nobody knows what the Mac used.
    static let longestGap: TimeInterval = 180

    /// - Parameters:
    ///   - total: What the whole Mac uses (`PowerSample.powerDrawWatts`).
    ///   - cpu: What the apps use. Left out, it is part of the rest, like a GPU without a reading.
    init(total: Double?, cpu: Double?, gpu: Double?, moments: [PowerMoment], day: ClosedRange<Double>?, now: Date) {
        self.now = now
        let start = now.timeIntervalSince1970 - PowerHour.seconds
        self.moments = moments.filter { $0.timestamp >= start - Self.longestGap && $0.timestamp <= now.timeIntervalSince1970 }
        hour = PowerHour(moments: self.moments, end: now.timeIntervalSince1970, longestGap: Self.longestGap)
        current = Values(total: total, cpu: cpu, gpu: gpu)
        self.day = day
    }

    var scrubPoints: [ChartPoint] {
        let start = now.timeIntervalSince1970 - PowerHour.seconds
        return moments.filter { $0.timestamp >= start }.map { ChartPoint(timestamp: $0.timestamp, value: $0.shares.totalWatts) }
    }

    /// The stored readings at the moment pointed at. Empty where nothing was recorded.
    func values(at moment: TimeInterval?) -> Values {
        guard let moment else { return current }
        guard let nearest = moments.min(by: { abs($0.timestamp - moment) < abs($1.timestamp - moment) }),
              abs(nearest.timestamp - moment) <= Self.longestGap / 2 else { return Values() }
        return Values(nearest.shares)
    }

    // MARK: Words

    static func number(_ watts: Double) -> String { String(format: watts < 99.95 ? "%.1f" : "%.0f", watts) }
    static func text(_ watts: Double?) -> String { watts.map { number($0) + " W" } ?? "—" }

    func sentence(pointing: Bool, hasTotal: Bool) -> String {
        guard hasTotal else { return pointing ? "Nothing was recorded then." : "The total is not known." }
        return pointing ? "What your Mac was using." : "What your Mac is using."
    }

    /// "Between 6 and 41 W today."
    func details(hasTotal: Bool) -> [String] {
        guard hasTotal else { return current.parts.isEmpty ? [] : ["This Mac reports only some parts."] }
        guard let day else { return [] }
        let low = Int(day.lowerBound.rounded()), high = Int(day.upperBound.rounded())
        return [low == high ? "About \(low) W today." : "Between \(low) and \(high) W today."]
    }
}

// MARK: - Live layers

/// The layers of the last hour, with the others stepping back behind the selected one.
struct PowerLayers: Hashable {
    private struct Band: Hashable {
        /// Start, two control points and end of each piece, from left to right along the top.
        let top: [[CGPoint]]
        let bottom: [[CGPoint]]
    }

    private let bands: [PowerPart: [Band]]
    private let plot: CGRect
    private let radius: CGFloat
    private let selected: PowerPart?
    private let isPaused: Bool

    init(_ reading: PowerReading?, _ layout: PowerLayout, selected: PowerPart?, isPaused: Bool) {
        plot = layout.plot
        radius = layout.plotRadius
        self.selected = selected
        self.isPaused = isPaused
        var bands: [PowerPart: [Band]] = [:]
        if let hour = reading?.hour {
            let plot = layout.plot
            func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: plot.minX + x * plot.width, y: plot.maxY - y / hour.maximum * plot.height) }
            for run in hour.runs {
                var lower: [[CGPoint]]?
                for part in PowerPart.allCases {
                    let top: [[CGPoint]]
                    if let edge = run.edges.indices.contains(part.rawValue) ? run.edges[part.rawValue] : nil, !edge.isEmpty {
                        top = edge.map { [point($0.start.x, $0.start.y), point($0.control1.x, $0.control1.y), point($0.control2.x, $0.control2.y), point($0.end.x, $0.end.y)] }
                    } else if let moment = run.moments.first {
                        // One reading alone is a thin bar.
                        let y = moment.values.prefix(part.rawValue + 1).reduce(0, +), middle = point(moment.timestamp, y)
                        let from = CGPoint(x: middle.x - 1, y: middle.y), to = CGPoint(x: middle.x + 1, y: middle.y)
                        top = [[from, from, to, to]]
                    } else { continue }
                    let bottom = lower ?? top.map { $0.map { CGPoint(x: $0.x, y: plot.maxY) } }
                    bands[part, default: []].append(Band(top: top, bottom: bottom))
                    lower = top
                }
            }
        }
        self.bands = bands
    }

    @MainActor static func draw(_ layers: PowerLayers, with painter: Painter) { painter.dimmed(if: layers.isPaused) { layers.draw(painter) } }

    private func draw(_ painter: Painter) {
        let stops = CutawayPalette.powerLayers(dark: painter.isDark)
        painter.within(Painter.rounded(plot, radius)) {
            for part in PowerPart.allCases.reversed() {
                let path = CGMutablePath()
                for band in bands[part] ?? [] { add(band, to: path) }
                let box = path.boundingBoxOfPath
                guard !box.isNull, box.height > 0.05 else { continue }
                let strength = selected == nil || selected == part ? 1 : CutawayPalette.quietPowerLayer
                painter.fill(
                    path, stops[part.rawValue].map { ($0.position, $0.color.withAlpha($0.color.alpha * strength)) },
                    from: CGPoint(x: 0, y: box.minY), to: CGPoint(x: 0, y: box.maxY))
            }
        }
    }

    private func add(_ band: Band, to path: CGMutablePath) {
        guard let first = band.top.first, let last = band.bottom.last else { return }
        path.move(to: first[0])
        for piece in band.top { path.addCurve(to: piece[3], control1: piece[1], control2: piece[2]) }
        path.addLine(to: last[3])
        for piece in band.bottom.reversed() { path.addCurve(to: piece[0], control1: piece[2], control2: piece[1]) }
        path.closeSubpath()
    }
}

/// The light behind the selected card, and the dots before the names.
struct PowerCards: Hashable {
    let layout: PowerLayout
    let selected: PowerPart?

    static func area(_ layout: PowerLayout) -> CGRect { layout.card(.cpu).union(layout.card(.rest)) }

    @MainActor static func draw(_ cards: PowerCards, with painter: Painter) {
        let skin = CutawayPalette.Skin(for: PowerArt.destination, dark: painter.isDark)
        if let selected = cards.selected { painter.cell(cards.layout.card(selected), radius: cards.layout.cardRadius, color: skin.selectedTab) }
        for (part, color) in zip(PowerPart.allCases, [skin.appTones[0], skin.appTones[1], skin.quietTone]) {
            painter.dot(at: cards.layout.dot(part), radius: 4, color: color)
        }
    }
}

/// The line at the moment pointed at, in the coordinates of the chart.
struct PowerPointer: Hashable {
    let x: CGFloat
    let height: CGFloat

    /// In whole points, so that the line is as sharp at every place.
    var area: CGRect { CGRect(x: x.rounded(.down) - 1, y: 0, width: 3, height: height) }

    @MainActor static func draw(_ pointer: PowerPointer, with painter: Painter) {
        let line = CGRect(x: pointer.x - 0.5, y: 0, width: 1, height: pointer.height)
        painter.fill(CGPath(rect: line, transform: nil), CutawayPalette.Skin(for: PowerArt.destination, dark: painter.isDark).text.withAlpha(0.5))
    }
}

// MARK: - Picture

struct PowerPicture: View {
    /// Nil until the first reading.
    let reading: PowerReading?
    var stage = PictureStage.full(PowerArt.destination, hasBattery: false)
    /// The part that stands out. A second click shows all again.
    @Binding var selected: PowerPart?
    /// The moment pointed at, which the whole panel shows.
    @Binding var scrub: ScrubModel
    var cache: PictureCache = .shared

    static let chart = "power"
    private let colors = Cutaway.colors(for: PowerArt.destination)

    var body: some View {
        let reading = stage.showsReading ? reading : nil, layout = PowerLayout(stage), isPaused = stage.moment == .paused
        let moment = reading.flatMap { reading in scrub.moment.flatMap { Self.isShown($0, reading) ? $0 : nil } }
        let values = reading?.values(at: moment) ?? PowerReading.Values()
        LayeredPicture(art: PowerArt(stage: stage), size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                PictureHeadline(
                    stage: stage, number: values.total.map(PowerReading.number), unit: "W",
                    sentence: reading?.sentence(pointing: moment != nil, hasTotal: values.total != nil),
                    spokenValue: values.total.map { "Power, \(PowerReading.number($0)) watts" },
                    details: reading?.details(hasTotal: values.total != nil || moment != nil))
                    .accessibilitySortPriority(9)
                if stage.showsDrawing {
                    let cards = PowerCards.area(layout)
                    PictureLiveLayer(reading: PowerCards(layout: layout, selected: selected), area: cards, draw: PowerCards.draw).place(cards).accessibilityHidden(true)
                    ForEach(PowerPart.allCases, id: \.self) { card($0, values, layout, isPaused: isPaused) }
                    PictureLiveLayer(reading: PowerLayers(reading, layout, selected: selected, isPaused: isPaused), area: layout.plot, draw: PowerLayers.draw)
                        .place(layout.plot).accessibilityHidden(true)
                    if let reading { surface(reading, moment, values, layout) }
                    axis(reading, moment, layout, isPaused: isPaused)
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }
    }

    static func isShown(_ moment: TimeInterval, _ reading: PowerReading) -> Bool {
        let end = reading.now.timeIntervalSince1970
        return moment >= end - PowerHour.seconds && moment <= end
    }

    private func card(_ part: PowerPart, _ values: PowerReading.Values, _ layout: PowerLayout, isPaused: Bool) -> some View {
        let watts = values.parts[part], frame = layout.card(part), name = layout.name(part), number = layout.number(part)
        return Button { selected = selected == part ? nil : part } label: {
            ZStack(alignment: .topLeading) {
                Text(part.title).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight)
                    .place(name.offsetBy(dx: 14 - frame.minX, dy: -frame.minY), alignment: .leading)
                Text(PowerReading.text(watts)).cutaway(Cutaway.Typography.cardNumber)
                    .foregroundStyle(watts == nil || isPaused ? colors.secondTextOnLight : colors.text)
                    .place(number.offsetBy(dx: -frame.minX, dy: -frame.minY), alignment: .leading)
            }
            .lineLimit(1)
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .contentShape(RoundedRectangle(cornerRadius: layout.cardRadius))
        }
        .buttonStyle(.plain)
        .place(frame)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(part.title), \(watts.map { PowerReading.number($0) + " watts" } ?? Self.missing(part, values))")
        .accessibilityAddTraits(selected == part ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selected = selected == part ? nil : part }
        .accessibilitySortPriority(Double(8 - part.rawValue))
    }

    /// Why a part has no number.
    static func missing(_ part: PowerPart, _ values: PowerReading.Values) -> String {
        part != .rest && values.total != nil ? "no reading, counted in the rest" : "no reading"
    }

    private func surface(_ reading: PowerReading, _ moment: TimeInterval?, _ values: PowerReading.Values, _ layout: PowerLayout) -> some View {
        let plot = layout.plot, points = reading.scrubPoints, end = reading.now.timeIntervalSince1970
        return ZStack(alignment: .topLeading) {
            if let moment {
                let pointer = PowerPointer(x: (1 - (end - moment) / PowerHour.seconds) * plot.width, height: plot.height)
                PictureLiveLayer(reading: pointer, area: pointer.area, draw: PowerPointer.draw).place(pointer.area)
            }
            Color.clear.contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let time = end - PowerHour.seconds * (1 - min(1, max(0, point.x / plot.width)))
                        scrub.point(at: time, on: Self.chart, points: points, longestGap: PowerReading.longestGap)
                    case .ended: scrub.leave(Self.chart)
                    }
                }
        }
        .frame(width: plot.width, height: plot.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: layout.plotRadius))
        .place(plot)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ChartText.summary("Power", "hour", points.map(\.value)) { PowerReading.number($0) + " watts" })
        .accessibilityValue(moment.map { "\(ChartText.ago(end - $0)), \(values.total.map { PowerReading.number($0) + " watts" } ?? "nothing recorded")" } ?? "")
        .accessibilityAdjustableAction { direction in
            scrub.step(by: direction == .increment ? 1 : -1, on: Self.chart, points: points)
        }
        .accessibilitySortPriority(5)
    }

    static func moment(_ moment: TimeInterval?, _ reading: PowerReading?, isPaused: Bool) -> String {
        guard let moment, let reading, reading.now.timeIntervalSince1970 - moment >= 0.5 else { return isPaused ? "Last reading" : "Now" }
        return ChartText.ago(reading.now.timeIntervalSince1970 - moment)
    }

    private func axis(_ reading: PowerReading?, _ moment: TimeInterval?, _ layout: PowerLayout, isPaused: Bool) -> some View {
        HStack(spacing: 0) {
            Text("1 hour ago").cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight)
            Spacer(minLength: 0)
            Text(Self.moment(moment, reading, isPaused: isPaused)).cutaway(Cutaway.Typography.smallNumberStrong).foregroundStyle(colors.text)
        }
        .lineLimit(1)
        .place(layout.axis)
        .accessibilityHidden(true)
    }
}

// MARK: - Gallery

#if DEBUG
extension PowerReading {
    /// The hour of the board, read from its picture: CPU, GPU and the rest at every minute. All of it is invented.
    static func board(scale: Double = 1, cpu hasCPU: Bool = true, gpu hasGPU: Bool = true, day: ClosedRange<Double>? = 6...41, without gap: Range<Int>? = nil) -> PowerReading {
        let hills: [(minute: Double, height: Double, width: Double)] = [(8, 6, 4), (26, 13, 4.5), (33, 6, 5), (41, 17, 4.5), (50, 9, 4)]
        let end = BoardMoment.now.timeIntervalSince1970
        func values(_ minute: Int) -> (cpu: Double, gpu: Double, rest: Double) {
            if minute == 59 { return (7.1, 1.4, 4.1) }
            let cpu = hills.reduce(5.5) { $0 + $1.height * exp(-pow((Double(minute) - $1.minute) / $1.width, 2) / 2) }
            return (cpu, 1.6 + 0.5 * sin(Double(minute) / 5), 4.1 + 0.15 * sin(Double(minute) / 3))
        }
        let moments = (0..<60).filter { !(gap?.contains($0) ?? false) }.compactMap { minute -> PowerMoment? in
            let one = values(minute)
            return PowerMoment(
                timestamp: end - Double(59 - minute) * 3600 / 59, total: (one.cpu + one.gpu + one.rest) * scale,
                cpu: hasCPU ? one.cpu * scale : nil, gpu: hasGPU ? one.gpu * scale : nil)
        }
        return PowerReading(
            total: 12.6 * scale, cpu: hasCPU ? 7.1 * scale : nil, gpu: hasGPU ? 1.4 * scale : nil, moments: moments,
            day: day.map { $0.lowerBound * scale...$0.upperBound * scale }, now: BoardMoment.now)
    }

    static func level(_ total: Double?, cpu: Double?, gpu: Double?, minutes: Int = 60) -> PowerReading {
        let end = BoardMoment.now.timeIntervalSince1970
        let moments = (0..<minutes).reversed().compactMap { PowerMoment(timestamp: end - Double($0) * 60, total: total, cpu: cpu, gpu: gpu) }
        return PowerReading(total: total, cpu: cpu, gpu: gpu, moments: moments, day: total.map { $0...$0 }, now: BoardMoment.now)
    }
}

extension GalleryPart {
    static let power: GalleryPart = {
        let full = PictureStage.full(PowerArt.destination, hasBattery: false)
        var headline = full
        headline.showsDrawing = false
        return GalleryPart(
            name: "power", destination: PowerArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                // A Mac mini; the picture is the same for the others, only the watts differ.
                powerCase("board", .board(), full), powerCase("studio", .board(scale: 9.4), full), powerCase("imac", .board(scale: 3.1), full),
                powerCase("0", .level(4, cpu: 0, gpu: 0), full), powerCase("50", .level(40, cpu: 20, gpu: 8), full), powerCase("100", .level(215, cpu: 120, gpu: 80), full),
                powerCase("selected-cpu", .board(), full, selected: .cpu), powerCase("selected-rest", .board(), full, selected: .rest),
                powerCase("pointed", .board(), full, minute: 41), powerCase("pointed-gap", .board(without: 20..<32), full, minute: 26),
                powerCase("no-gpu", .board(gpu: false), full), powerCase("only-total", .board(cpu: false, gpu: false, day: nil), full),
                powerCase("no-total", .level(nil, cpu: 7.1, gpu: 1.4), full), powerCase("gap", .board(without: 20..<32), full),
                powerCase("one-reading", .level(14, cpu: 6, gpu: 2, minutes: 1), full),
                powerCase("paused", .board(), full.with(.paused)), powerCase("first", nil, full.with(.first)),
                powerCase("missing", nil, full.with(.missing("No power reading. macOS is not reporting it right now."))),
                powerCase("headline", .board(), headline),
                powerCase("low", .board(), full.low(0.5)), powerCase("low-selected", .board(scale: 9.4), full.low(0.5), selected: .cpu),
            ])
    }()

    private static func powerCase(_ name: String, _ reading: PowerReading?, _ stage: PictureStage, selected: PowerPart? = nil, minute: Int? = nil) -> GalleryCase {
        let art = PowerArt(stage: stage), layout = PowerLayout(stage), isPaused = stage.moment == .paused
        var scrub = ScrubModel()
        if let minute, let reading {
            scrub.point(at: reading.now.timeIntervalSince1970 - Double(59 - minute) * 3600 / 59, on: PowerPicture.chart, points: reading.scrubPoints, longestGap: PowerReading.longestGap)
        }
        let layers = PowerLayers(reading, layout, selected: selected, isPaused: isPaused), moment = scrub.moment, model = scrub
        return GalleryCase(
            name: name, board: "A-Power",
            picture: {
                AnyView(PowerPicture(reading: reading, stage: stage, selected: .constant(selected), scrub: .constant(model), cache: $0).onPanelLight(stage, $0))
            },
            ground: { painter in
                art.drawBack(painter)
                guard stage.showsDrawing else { return }
                PowerCards.draw(PowerCards(layout: layout, selected: selected), with: painter)
                PowerLayers.draw(layers, with: painter)
                guard let moment, let reading else { return }
                let share = 1 - (reading.now.timeIntervalSince1970 - moment) / PowerHour.seconds
                painter.within(Painter.rounded(layout.plot, layout.plotRadius)) {
                    painter.context.translateBy(x: layout.plot.minX, y: layout.plot.minY)
                    PowerPointer.draw(PowerPointer(x: share * layout.plot.width, height: layout.plot.height), with: painter)
                }
            },
            fixed: art.drawBack, places: PowerPart.allCases.map(layout.card) + [layout.plot],
            texts: powerTexts(reading, layout, stage, moment))
    }

    private static func powerTexts(_ reading: PowerReading?, _ layout: PowerLayout, _ stage: PictureStage, _ moment: TimeInterval?) -> [GalleryText] {
        typealias Style = Cutaway.Typography
        let values = reading?.values(at: moment) ?? PowerReading.Values(), isLive = stage.moment == .live
        var texts = GalleryText.headline(hasReading: values.total != nil && isLive)
        guard stage.showsDrawing else { return texts }
        for part in PowerPart.allCases {
            let name = layout.name(part)
            texts += [
                .written("name of a part", part.title, Style.small, in: CGRect(x: name.minX + 14, y: name.minY, width: name.width - 14, height: 16), color: \.secondTextOnLight),
                .written("watts of a part", PowerReading.text(values.parts[part]), Style.cardNumber, in: layout.number(part), color: values.parts[part] == nil || !isLive ? \.secondTextOnLight : \.text),
            ].compactMap { $0 }
        }
        texts += [
            .written("start", "1 hour ago", Style.small, in: layout.axis, color: \.secondTextOnLight),
            .written("moment", PowerPicture.moment(moment, reading, isPaused: stage.moment == .paused), Style.smallNumberStrong, in: layout.axis, .trailing),
        ].compactMap { $0 }
        return texts
    }
}
#endif
