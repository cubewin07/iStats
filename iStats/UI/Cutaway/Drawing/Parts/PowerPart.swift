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
    /// The lowest and highest today, or since iStats began to read.
    let day: PowerDay?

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
    init(total: Double?, cpu: Double?, gpu: Double?, moments: [PowerMoment], day: PowerDay?, now: Date) {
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

    /// "Between 6 and 41 W today." or "Between 6 and 41 W since 09:12."
    func details(hasTotal: Bool, clock: (Date) -> String = { $0.formatted(date: .omitted, time: .shortened) }) -> [String] {
        guard hasTotal else { return current.parts.isEmpty ? [] : ["This Mac reports only some parts."] }
        guard let day else { return [] }
        let low = Int(day.range.lowerBound.rounded()), high = Int(day.range.upperBound.rounded()), words = day.words(clock: clock)
        if low == high { return ["About \(low) W \(words)."] }
        return ["Between \(low) and \(high) W \(words).", "\(low) to \(high) W \(words)."]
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

// MARK: - Picture

struct PowerPicture: View {
    /// Nil until the first reading.
    let reading: PowerReading?
    var stage = PictureStage.full(PowerArt.destination, hasBattery: false)
    /// The part that stands out. A second click shows all again.
    @Binding var selected: PowerPart?
    /// The moment pointed at. Not observed: only the numbers and the line follow it.
    let scrub: ChartScrub
    var cache: PictureCache = .shared

    static let chart = "power"
    private let colors = Cutaway.colors(for: PowerArt.destination)
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    private func clock(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    var body: some View {
        let reading = stage.showsReading ? reading : nil, layout = PowerLayout(stage), isPaused = stage.moment == .paused
        let values = reading?.current ?? PowerReading.Values()
        // Live, its number and words follow the pointer.
        let isPointed = stage.moment == .live && stage.showsDrawing && reading != nil
        LayeredPicture(art: PowerArt(stage: stage), size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                PictureHeadline(
                    stage: stage, number: values.total.map(PowerReading.number), unit: "W",
                    sentence: reading?.sentence(pointing: false, hasTotal: values.total != nil),
                    spokenValue: values.total.map { "Power, \(PowerReading.number($0)) watts" },
                    details: reading?.details(hasTotal: values.total != nil, clock: clock))
                    .opacity(isPointed ? 0 : 1)
                    .accessibilityHidden(false)
                    .accessibilitySortPriority(9)
                if stage.showsDrawing {
                    let cards = PowerCards.area(layout)
                    PictureLiveLayer(reading: PowerCards(layout: layout, selected: selected), area: cards, draw: PowerCards.draw).place(cards).accessibilityHidden(true)
                    ForEach(PowerPart.allCases, id: \.self) { card($0, values, layout) }
                    PictureLiveLayer(reading: PowerLayers(reading, layout, selected: selected, isPaused: isPaused), area: layout.plot, draw: PowerLayers.draw)
                        .place(layout.plot).accessibilityHidden(true)
                    if let reading { surface(reading, layout) }
                    PointedText(
                        destination: PowerArt.destination,
                        items: { Self.texts(reading, at: $0, layout, hasHeadline: isPointed, isPaused: isPaused, clock: clock) }, scrub: scrub)
                        .frame(width: stage.size.width, height: stage.size.height)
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

    private func card(_ part: PowerPart, _ values: PowerReading.Values, _ layout: PowerLayout) -> some View {
        let watts = values.parts[part], frame = layout.card(part), name = layout.name(part)
        return Button { selected = selected == part ? nil : part } label: {
            ZStack(alignment: .topLeading) {
                Text(part.title).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight)
                    .place(name.offsetBy(dx: 14 - frame.minX, dy: -frame.minY), alignment: .leading)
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

    private func surface(_ reading: PowerReading, _ layout: PowerLayout) -> some View {
        let plot = layout.plot, points = reading.scrubPoints, end = reading.now.timeIntervalSince1970
        let scale = ChartPlot(start: end - PowerHour.seconds, end: end, maximum: reading.hour.maximum, rect: CGRect(origin: .zero, size: plot.size))
        return ChartPointer(
            chart: Self.chart, destination: PowerArt.destination, size: plot.size, plot: scale, points: points, longestGap: PowerReading.longestGap,
            summary: ChartText.summary("Power", "hour", points.map(\.value)) { PowerReading.number($0) + " watts" },
            spoken: { moment in
                let words = reading.values(at: moment).total.map { PowerReading.number($0) + " watts" } ?? "nothing recorded"
                return moment.map { "\(ChartText.ago(end - $0)), \(words)" } ?? "now \(words)"
            },
            dots: { _ in [] }, scrub: scrub)
            .clipShape(RoundedRectangle(cornerRadius: layout.plotRadius))
            .place(plot)
            .accessibilitySortPriority(5)
    }

    /// Everything that follows the pointer: the number at the top with its words, the watts of each part, and the time.
    static func texts(
        _ reading: PowerReading?, at moment: TimeInterval?, _ layout: PowerLayout, hasHeadline: Bool, isPaused: Bool, clock: (Date) -> String
    ) -> [PointedText.Item] {
        typealias Style = Cutaway.Typography
        // Another chart may show older moments.
        let moment = reading.flatMap { reading in moment.flatMap { isShown($0, reading) ? $0 : nil } }
        let values = reading?.values(at: moment) ?? PowerReading.Values()
        var items = PowerPart.allCases.map { part in
            PointedText.Item(
                text: PowerReading.text(values.parts[part]), style: Style.cardNumber, isQuiet: values.parts[part] == nil || isPaused, place: layout.number(part))
        }
        items.append(.init(text: "1 hour ago", style: Style.small, isQuiet: true, place: layout.axis))
        items.append(.init(text: self.moment(moment, reading, isPaused: isPaused), style: Style.smallNumberStrong, place: layout.axis, side: .right))
        guard hasHeadline, let reading else { return items }

        // As `PictureHeadline`, which has the same words for VoiceOver.
        let number = CGRect(x: 20, y: 52, width: 200, height: 62), text = values.total.map(PowerReading.number) ?? "—"
        let baseline = PointedText.baseline(of: Style.mainNumber, in: number)
        items.append(.init(text: text, style: Style.mainNumber, isQuiet: values.total == nil, place: number))
        var x = number.minX + PointedText.width(text, Style.mainNumber)
        if values.total != nil {
            let unit = CGRect(x: x + 2, y: 52, width: 60, height: 62)
            items.append(.init(text: "W", style: Style.mainUnitSymbol, isQuiet: true, place: unit, baseline: baseline))
            x = unit.minX + PointedText.width("W", Style.mainUnitSymbol)
        }
        x += 15
        let first = reading.sentence(pointing: moment != nil, hasTotal: values.total != nil)
        let details = reading.details(hasTotal: values.total != nil || moment != nil, clock: clock)
        let second = details.first { x + PointedText.width($0, Style.body) <= 402 }
        func line(_ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 402 - x, height: 19) }
        items.append(.init(text: first, style: Style.bodyStrong, place: line(second == nil ? 86 : 67)))
        if let second { items.append(.init(text: second, style: Style.body, isQuiet: true, place: line(86))) }
        return items
    }

    static func moment(_ moment: TimeInterval?, _ reading: PowerReading?, isPaused: Bool) -> String {
        guard let moment, let reading, reading.now.timeIntervalSince1970 - moment >= 0.5 else { return isPaused ? "Last reading" : "Now" }
        return ChartText.ago(reading.now.timeIntervalSince1970 - moment)
    }
}

// MARK: - Gallery

#if DEBUG
extension PowerReading {
    /// The hour of the board, read from its picture: CPU, GPU and the rest at every minute. All of it is invented.
    static func board(scale: Double = 1, cpu hasCPU: Bool = true, gpu hasGPU: Bool = true, day: ClosedRange<Double>? = 6...41, since: Date? = nil, without gap: Range<Int>? = nil) -> PowerReading {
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
            day: day.map { PowerDay(range: $0.lowerBound * scale...$0.upperBound * scale, since: since) }, now: BoardMoment.now)
    }

    static func level(_ total: Double?, cpu: Double?, gpu: Double?, minutes: Int = 60) -> PowerReading {
        let end = BoardMoment.now.timeIntervalSince1970
        let moments = (0..<minutes).reversed().compactMap { PowerMoment(timestamp: end - Double($0) * 60, total: total, cpu: cpu, gpu: gpu) }
        return PowerReading(total: total, cpu: cpu, gpu: gpu, moments: moments, day: total.map { PowerDay(range: $0...$0) }, now: BoardMoment.now)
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
        // A panel that closes lets go of the pointer, so each picture has its own.
        func scrub() -> ChartScrub {
            let scrub = ChartScrub()
            if let minute, let reading {
                scrub.change {
                    $0.point(
                        at: reading.now.timeIntervalSince1970 - Double(59 - minute) * 3600 / 59, on: PowerPicture.chart, points: reading.scrubPoints,
                        longestGap: PowerReading.longestGap)
                }
            }
            return scrub
        }
        let layers = PowerLayers(reading, layout, selected: selected, isPaused: isPaused), moment = scrub().model.moment
        return GalleryCase(
            name: name, board: "A-Power",
            picture: {
                AnyView(PowerPicture(reading: reading, stage: stage, selected: .constant(selected), scrub: scrub(), cache: $0).onPanelLight(stage, $0))
            },
            ground: { painter in
                art.drawBack(painter)
                guard stage.showsDrawing else { return }
                PowerCards.draw(PowerCards(layout: layout, selected: selected), with: painter)
                PowerLayers.draw(layers, with: painter)
                if let moment, let reading {
                    // The line of `ChartPointer`.
                    let plot = layout.plot, share = 1 - (reading.now.timeIntervalSince1970 - moment) / PowerHour.seconds
                    let line = CGRect(x: plot.minX + share * plot.width - 0.5, y: plot.minY, width: 1, height: plot.height)
                    painter.fill(CGPath(rect: line, transform: nil), CutawayPalette.Skin(for: PowerArt.destination, dark: painter.isDark).text.withAlpha(0.5))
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
