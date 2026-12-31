import SwiftUI
import iStatsCore

/// The GPU picture: a frosted screen whose cells show the last minute, and the three steps of drawing beside it.
/// Measures are those of the boards `A-GPU` and `A-GPU-Missing`.
struct GPUArt: PictureArt {
    static let destination = PanelDestination.category(.gpu)
    static let columns = 22, rows = 13

    /// Nil if macOS does not say.
    let screens: Int?
    let stage: PictureStage

    /// On a low screen a step leaves out what it does, and the readings below share a line with their names.
    var isLow: Bool { stage.scale < 0.76 }
    /// Below that, 13 rows would be thin strips.
    var shownRows: Int { isLow ? 7 : Self.rows }

    var id: String { "gpu-\(min(screens ?? 0, 2))" }

    enum Step: Int, CaseIterable { case tiler, renderer, display }

    var screen: CGRect { stage.rect(CGRect(x: 14, y: 124, width: 246, height: 162)) }

    /// The board has cells of 8.2 pt every 9.8 pt, which no display shows sharply. Whole points move a column by at
    /// most 2 pt.
    var grid: CellGrid {
        let area = stage.rect(CGRect(x: 28, y: 141, width: 218, height: 128)).integral
        return CellGrid(
            x: area.minX, y: area.minY, width: area.width, height: area.height, columns: Self.columns, rows: shownRows,
            gapX: 2, gapY: 2, cornerRadius: 2.7)
    }
    var liveArea: CGRect { stage.rect(CGRect(x: 28, y: 141, width: 218, height: 128)).integral }

    func place(_ step: Step) -> CGRect {
        stage.rect(CGRect(x: 268, y: 124 + CGFloat(step.rawValue) * 56, width: 138, height: 50))
    }

    /// Power, temperature and memory.
    func place(ofFact index: Int) -> CGRect {
        // In one line the memory needs the most room.
        let places: [(CGFloat, CGFloat)] = isLow ? [(22, 102), (126, 114), (242, 164)] : [(22, 104), (129.5, 126), (258.5, 147)]
        let (x, width) = places[index]
        return stage.rect(CGRect(x: x, y: 298, width: width, height: 38))
    }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        painter.card(painter.snapped(screen), radius: isLow ? 20 : Cutaway.Radius.picture, of: Self.destination)
        for cell in grid.cells {
            painter.cell(painter.snapped(cell.rect), radius: grid.cornerRadius, color: CutawayPalette.gpuDarkCell(dark: painter.isDark))
        }
        for step in Step.allCases {
            painter.card(painter.snapped(place(step)), radius: isLow ? 11 : 17, of: Self.destination)
        }
        for (step, color) in [(Step.tiler, CutawayPalette.gpuTiler(dark: painter.isDark)), (.renderer, CutawayPalette.gpuRenderer(dark: painter.isDark))] {
            // In the middle of the name.
            let y = place(step).midY - (isLow ? 4 : 12)
            painter.cell(painter.snapped(CGRect(x: place(step).minX + 13, y: y, width: 8, height: 8)), radius: 4, color: color)
        }
        drawScreens(painter)
    }

    /// A Mac with its own screen and another one, or a single screen.
    private func drawScreens(_ painter: Painter) {
        guard let screens, screens > 0 else { return }
        let context = painter.context
        context.saveGState()
        context.translateBy(x: place(.display).maxX - 46, y: painter.snapped(place(.display)).midY - 10)
        context.setStrokeColor(CutawayPalette.Skin(for: Self.destination, dark: painter.isDark).text.cgColor)
        context.setLineWidth(1.3)
        if screens > 1 {
            context.addPath(Painter.rounded(CGRect(x: 1, y: 6, width: 12, height: 8.5), 2))
            context.strokePath()
        }
        context.addPath(Painter.rounded(CGRect(x: 17, y: 1.5, width: 16, height: 11), 2))
        context.move(to: CGPoint(x: 25, y: 12.5))
        context.addLine(to: CGPoint(x: 25, y: 16.5))
        context.strokePath()
        context.setLineCap(.round)
        if screens > 1 {
            context.move(to: CGPoint(x: 0, y: 16.5))
            context.addLine(to: CGPoint(x: 14, y: 16.5))
        }
        context.move(to: CGPoint(x: 21.5, y: 16.5))
        context.addLine(to: CGPoint(x: 28.5, y: 16.5))
        context.strokePath()
        context.restoreGState()
    }
}

// MARK: - Reading

/// What the picture shows. Two equal readings draw nothing. Anything macOS does not report is nil.
struct GPUReading: Equatable {
    /// Lit cells of one column, counted from the bottom.
    struct Column: Hashable {
        let renderer: Int
        let tiler: Int
        static let empty = Column(renderer: 0, tiler: 0)
    }

    let percent: Double?
    let renderer: Double?
    let tiler: Double?
    /// The last minute, oldest first.
    let columns: [Column]
    let watts: Double?
    let temperature: String?
    let memory: String?
    let screens: Int?
    let sentence: String?

    /// The cells below a load: one for each 4.1%, as on the board. That alone would fill the screen at 53%, so the top
    /// three rows share everything above 41%.
    static func rows(_ percent: Double) -> Int {
        guard percent.isFinite else { return 0 }
        let load = min(max(percent, 0), 100), light = 41.0, rows = Double(GPUArt.rows)
        return Int((load <= light ? load / 4.1 : 10 + (load - light) / (100 - light) * (rows - 10)).rounded())
    }

    /// The tiler lies on the renderer. If it works at all, it keeps one cell.
    static func column(renderer: Double, tiler: Double) -> Column {
        let tilerCells = tiler >= 0.5 ? max(1, rows(renderer + tiler) - rows(renderer)) : 0
        return Column(renderer: min(rows(renderer), GPUArt.rows - tilerCells), tiler: tilerCells)
    }

    /// One column for each part of the minute. Time without readings stays empty.
    static func columns(renderer: [MinuteCurve.Point], tiler: [MinuteCurve.Point]) -> [Column] {
        let count = GPUArt.columns
        return (0..<count).map { index in
            let x = Double(index) / Double(count - 1)
            guard let value = value(renderer, at: x) else { return .empty }
            return column(renderer: value, tiler: Self.value(tiler, at: x) ?? 0)
        }
    }

    private static func value(_ points: [MinuteCurve.Point], at x: Double) -> Double? {
        guard let next = points.firstIndex(where: { $0.x >= x - 1e-9 }) else { return nil }
        let b = points[next]
        if abs(b.x - x) < 1e-9 { return b.value }
        guard next > 0 else { return nil }
        let a = points[next - 1]
        return a.value + (b.value - a.value) * (x - a.x) / (b.x - a.x)
    }
}

extension GPUReading {
    /// - Parameter history: Oldest first, the newest being `sample`.
    init(sample: Sample<GPUSample>, history: [Sample<GPUSample>], unit: Units.TemperatureUnit = .celsius) {
        let gpu = sample.value
        func known(_ value: Double?) -> Double? { value.flatMap { $0.isFinite ? $0 : nil } }
        percent = known(gpu.utilization)
        renderer = known(gpu.rendererUtilization)
        tiler = known(gpu.tilerUtilization)
        watts = known(gpu.powerWatts)
        temperature = known(gpu.tempCelsius).map {
            "\(Int((unit == .fahrenheit ? Units.celsiusToFahrenheit($0) : $0).rounded()))°"
        }
        memory = gpu.memoryUsed.map { Self.memory($0, of: gpu.recommendedMaxMemory) }
        screens = gpu.displayCount
        sentence = PanelSentences.gpu(gpu).map { "\($0) Below is the last minute." }

        // Without the engines, the whole chip takes the place of the renderer.
        let hasEngines = renderer != nil
        func load(_ value: GPUSample) -> Double? { known(hasEngines ? value.rendererUtilization : value.utilization) }
        func minute(_ value: (GPUSample) -> Double?) -> [MinuteCurve.Point] {
            MinuteCurve.points(history.compactMap { old in
                value(old.value).map { (secondsAgo: sample.timestamp.timeIntervalSince(old.timestamp), value: $0) }
            })
        }
        guard let now = load(gpu) else {
            columns = []
            return
        }
        var columns = Self.columns(renderer: minute(load), tiler: hasEngines ? minute { known($0.tilerUtilization) } : [])
        // The first reading has no line yet.
        columns[columns.count - 1] = Self.column(renderer: now, tiler: hasEngines ? tiler ?? 0 : 0)
        self.columns = columns
    }

    /// "2.1 of 27 GB".
    static func memory(_ used: UInt64, of most: UInt64?) -> String {
        let used = MemoryReading.parts(used)
        guard let most, most > 0 else { return "\(used.number) \(used.unit)" }
        let all = MemoryReading.parts(most, digits: 0)
        return used.unit == all.unit ? "\(used.number) of \(all.number) \(all.unit)" : "\(used.number) \(used.unit) of \(all.number) \(all.unit)"
    }
}

// MARK: - Live layer

struct GPULive: Hashable {
    /// Counted in 13 rows. Empty without a reading.
    let columns: [GPUReading.Column]
    var isPaused = false

    /// The same column on a screen with fewer rows. A tiler that works keeps its cell.
    static func fitted(_ column: GPUReading.Column, rows: Int) -> GPUReading.Column {
        guard rows != GPUArt.rows else { return column }
        func fit(_ cells: Int) -> Int { Int((Double(cells * rows) / Double(GPUArt.rows)).rounded()) }
        let all = max(fit(column.renderer + column.tiler), column.renderer + column.tiler > 0 ? 1 : 0)
        let tiler = column.tiler > 0 ? max(1, all - fit(column.renderer)) : 0
        return .init(renderer: all - tiler, tiler: tiler)
    }

    func draw(_ art: GPUArt, with painter: Painter) {
        let grid = art.grid
        let renderer = CGMutablePath(), tiler = CGMutablePath()
        for (index, column) in columns.prefix(grid.columns).enumerated() {
            let column = Self.fitted(column, rows: grid.rows)
            for row in 0..<min(grid.rows, column.renderer + column.tiler) {
                let cell = painter.snapped(grid.cell((grid.rows - 1 - row) * grid.columns + index).rect)
                (row < column.renderer ? renderer : tiler).addPath(Painter.rounded(cell, grid.cornerRadius))
            }
        }
        painter.dimmed(if: isPaused) {
            // From 50 and 20 to 138 on the board, whose drawing begins at 132.
            func y(_ board: CGFloat) -> CGFloat { art.stage.rect(CGRect(x: 0, y: 132 + board, width: 0, height: 0)).minY }
            painter.cells(renderer, stops: CutawayPalette.gpuRendererCells(dark: painter.isDark), top: y(50), bottom: y(138))
            painter.cells(tiler, stops: CutawayPalette.gpuTilerCells(dark: painter.isDark), top: y(20), bottom: y(138))
        }
    }
}

// MARK: - Picture

struct GPUPicture: View {
    static let missing = "No GPU reading. macOS is not reporting it right now."

    /// Nil until the first reading. Temperature and memory can be known without the load.
    let reading: GPUReading?
    var stage = PictureStage.full(GPUArt.destination)
    var cache: PictureCache = .shared

    private let colors = Cutaway.colors(for: GPUArt.destination)

    /// A reading without the load is a missing one.
    private var moment: PictureStage.Moment {
        stage.moment == .live && reading != nil && reading?.percent == nil ? .missing(Self.missing) : stage.moment
    }

    /// Nothing while waiting, turned off or without access, whatever was read before.
    private var shown: GPUReading? {
        switch stage.moment {
        case .live, .paused: return reading
        case .first, .missing: return nil
        }
    }

    /// The reading if it says how busy the GPU is.
    private var load: GPUReading? {
        switch moment {
        case .live, .paused: return reading?.percent == nil ? nil : reading
        case .first, .missing: return nil
        }
    }

    private var empty: String { moment == .first ? "" : "—" }

    var body: some View {
        let art = GPUArt(screens: shown?.screens, stage: stage)
        LayeredPicture(art: art, size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                PictureHeadline(
                    stage: headlineStage, number: load?.percent.map(ChipReading.whole), unit: "%", sentence: shown?.sentence,
                    spokenValue: load?.percent.map { "GPU, \(ChipReading.whole($0)) percent" })
                    .accessibilitySortPriority(10)
                if stage.showsDrawing {
                    PictureLiveLayer(reading: GPULive(columns: load?.columns ?? [], isPaused: moment == .paused), area: art.liveArea) { $0.draw(art, with: $1) }
                        .place(art.liveArea)
                        .accessibilityHidden(true)
                    step(.tiler, "Tiler", "sorts shapes", percent: load?.tiler, art)
                    step(.renderer, "Renderer", "fills pixels", percent: load?.renderer, art)
                    display(art)
                    fact(0, "Power", load?.watts.map { String(format: "%.1f W", $0) }, art)
                    fact(1, "Temperature", shown?.temperature, art)
                    fact(2, "Memory", shown?.memory, art)
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            // In reading order; by itself SwiftUI starts at the bottom.
            .accessibilityElement(children: .contain)
        }
    }

    private var headlineStage: PictureStage {
        var stage = stage
        stage.moment = moment
        return stage
    }

    private func step(_ step: GPUArt.Step, _ name: String, _ note: String, percent: Double?, _ art: GPUArt) -> some View {
        let value = percent.map { ChipReading.whole($0) + "%" } ?? empty
        return HStack(spacing: 0) {
            label(name, note, indent: 14, art)
            Spacer(minLength: 0)
            // "100%" is a little smaller, or it does not fit beside "Renderer".
            Text(value).cutaway(value.count > 3 ? Cutaway.Typography.bodyStrong : Cutaway.Typography.stepNumber)
                .foregroundStyle(colors.text).fixedSize()
        }
        .lineLimit(1)
        .padding(.horizontal, 13)
        .place(art.place(step), alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(note), \(percent.map { ChipReading.whole($0) + " percent" } ?? "no reading")")
        .accessibilitySortPriority(Double(9 - step.rawValue))
    }

    private func display(_ art: GPUArt) -> some View {
        let count = shown?.screens
        let note = count.map { $0 == 1 ? "1 screen" : "\($0) screens" } ?? empty
        return label("Display", note, indent: 0, art)
            .padding(.leading, 13)
            .place(art.place(.display), alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Display, \(count == nil ? "no reading" : note)")
            .accessibilitySortPriority(7)
    }

    private func label(_ name: String, _ note: String, indent: CGFloat, _ art: GPUArt) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 16).padding(.leading, indent)
            if !art.isLow {
                Text(note).cutaway(Cutaway.Typography.stepNote).foregroundStyle(colors.secondTextOnLight).frame(height: 16).offset(y: 1)
            }
        }
        .fixedSize()
    }

    private func fact(_ index: Int, _ name: String, _ value: String?, _ art: GPUArt) -> some View {
        let layout = art.isLow ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 5)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        return layout {
            Text(name).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight).frame(height: 17)
            Text(value ?? empty).cutaway(Cutaway.Typography.coreNumber).foregroundStyle(colors.text).frame(height: 21)
        }
        .lineLimit(1)
        .place(art.place(ofFact: index), alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value ?? "no reading")")
        .accessibilitySortPriority(Double(6 - index))
    }
}

// MARK: - Gallery

#if DEBUG
extension GalleryPart {
    static let gpu: GalleryPart = {
        // The board's own minute.
        let renderer = [17, 16, 15.1, 14.9, 15.8, 17.1, 18.5, 19.9, 22, 25, 29, 33.3, 36.8, 37.7, 34.8, 29.9, 25, 21.6, 19.8, 19.2, 19, 19]
        let tiler = [5.4, 5.3, 5.2, 5, 4.8, 4.6, 4.4, 4.2, 4, 3.6, 3.2, 2.7, 2.4, 2.7, 3.7, 5.1, 6.3, 7.2, 7.7, 7.9, 8, 8]
        func steady(_ value: Double) -> [Double] { Array(repeating: value, count: GPUArt.columns) }
        func reading(_ percent: Double?, _ renderer: [Double], _ tiler: [Double], _ watts: Double?) -> GPUReading {
            GPUReading(
                percent: percent, renderer: renderer.last, tiler: tiler.last,
                columns: zip(renderer, tiler).map { GPUReading.column(renderer: $0, tiler: $1) }, watts: watts, temperature: "51°",
                memory: "2.1 of 27 GB", screens: 2,
                sentence: PanelSentences.gpu(GPUSample(utilization: percent, powerWatts: watts)).map { "\($0) Below is the last minute." })
        }
        let full = PictureStage.full(GPUArt.destination)
        let board = reading(22, renderer, tiler, 4.6), busy = reading(100, steady(100), steady(38), 38.2)
        return GalleryPart(
            name: "gpu", destination: GPUArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                gpuCase("board", board, full),
                gpuCase("0", reading(0, steady(0), steady(0), 0), full),
                gpuCase("50", reading(50, steady(44), steady(12), 12.4), full),
                gpuCase("100", busy, full),
                gpuCase("missing", board: "A-GPU-Missing", reading(nil, [], [], nil), full),
                gpuCase("first", nil, full.with(.first)),
                gpuCase("paused", board, full.with(.paused)),
                gpuCase("low", board, full.low(0.5)),
                gpuCase("low-100", busy, full.low(0.5)),
                gpuCase("lower", board, full.low(0.8)),
            ])
    }()

    private static func gpuCase(_ name: String, board: String = "A-GPU", _ reading: GPUReading?, _ stage: PictureStage) -> GalleryCase {
        let art = GPUArt(screens: reading?.screens, stage: stage)
        let live = GPULive(columns: reading?.columns ?? [], isPaused: stage.moment == .paused)
        var texts = GalleryText.headline(hasReading: reading?.percent != nil && stage.moment != .paused)
        for step in GPUArt.Step.allCases {
            let place = art.place(step), top = place.midY - (art.isLow ? 8 : 16)
            texts.append(.init(name: "\(step)", rect: CGRect(x: place.minX + 13, y: top, width: 74, height: 16), color: \.text))
            if !art.isLow { texts.append(.init(name: "\(step) note", rect: CGRect(x: place.minX + 13, y: top + 17, width: 74, height: 16), color: \.secondTextOnLight)) }
            if step != .display { texts.append(.init(name: "\(step) number", rect: CGRect(x: place.maxX - 56, y: place.midY - 11, width: 44, height: 22), color: \.text)) }
        }
        for (index, fact) in ["power", "temperature", "memory"].enumerated() {
            let place = art.place(ofFact: index), x = place.minX - 1
            if art.isLow {
                let line = CGRect(x: x, y: place.midY - 11, width: place.width, height: 22)
                texts.append(.init(name: fact, rect: line, color: \.secondTextOnLight))
                texts.append(.init(name: "\(fact) number", rect: line, color: \.text))
            } else {
                texts.append(.init(name: fact, rect: CGRect(x: x, y: place.midY - 19, width: 110, height: 17), color: \.secondTextOnLight))
                texts.append(.init(name: "\(fact) number", rect: CGRect(x: x, y: place.midY - 2, width: 110, height: 21), color: \.text))
            }
        }
        return GalleryCase(
            name: name, board: board,
            picture: { cache in AnyView(GPUPicture(reading: reading, stage: stage, cache: cache).onPanelLight(stage, cache)) },
            ground: {
                art.drawBack($0)
                live.draw(art, with: $0)
            },
            fixed: art.drawBack,
            places: art.grid.cells.map(\.rect), texts: texts)
    }
}
#endif
