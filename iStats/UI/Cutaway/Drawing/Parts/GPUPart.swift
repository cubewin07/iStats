import SwiftUI
import iStatsCore

/// The GPU picture: a frosted screen whose cells show the last minute, and the three steps of drawing beside it.
/// Measures are those of the boards `A-GPU` and `A-GPU-Missing`.
struct GPUArt: PictureArt {
    static let destination = PanelDestination.category(.gpu)
    /// Height of the picture on the board, down to the tabs.
    static let height: CGFloat = 348
    static let screen = CGRect(x: 14, y: 124, width: 246, height: 162)
    /// The board has cells of 8.2 pt every 9.8 pt, which no display shows sharply. Whole points move a column by at
    /// most 2 pt.
    static let grid = CellGrid(
        x: 28, y: 141, width: 218, height: 128, columns: 22, rows: 13, gapX: 2, gapY: 2, cornerRadius: 2.7)
    static let liveArea = CGRect(x: 28, y: 141, width: 218, height: 128)

    /// Nil if macOS does not say.
    let screens: Int?

    var id: String { "gpu-\(min(screens ?? 0, 2))" }

    enum Step: Int, CaseIterable { case tiler, renderer, display }

    static func place(_ step: Step) -> CGRect {
        CGRect(x: 268, y: 124 + CGFloat(step.rawValue) * 56, width: 138, height: 50)
    }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        painter.card(Self.screen, radius: Cutaway.Radius.picture, of: Self.destination)
        for index in 0..<Self.grid.count {
            painter.cell(Self.grid.cell(index).rect, radius: Self.grid.cornerRadius, color: CutawayPalette.gpuDarkCell(dark: painter.isDark))
        }
        for step in Step.allCases {
            painter.card(Self.place(step), radius: 17, of: Self.destination)
        }
        for (step, color) in [(Step.tiler, CutawayPalette.gpuTiler(dark: painter.isDark)), (.renderer, CutawayPalette.gpuRenderer(dark: painter.isDark))] {
            painter.cell(CGRect(x: Self.place(step).minX + 13, y: Self.place(step).minY + 13, width: 8, height: 8), radius: 4, color: color)
        }
        drawScreens(painter)
    }

    /// A Mac with its own screen and another one, or a single screen.
    private func drawScreens(_ painter: Painter) {
        guard let screens, screens > 0 else { return }
        let context = painter.context
        context.saveGState()
        context.translateBy(x: Self.place(.display).maxX - 46, y: Self.place(.display).minY + 15)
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
        let load = min(max(percent, 0), 100), light = 41.0, rows = Double(GPUArt.grid.rows)
        return Int((load <= light ? load / 4.1 : 10 + (load - light) / (100 - light) * (rows - 10)).rounded())
    }

    /// The tiler lies on the renderer. If it works at all, it keeps one cell.
    static func column(renderer: Double, tiler: Double) -> Column {
        let tilerCells = tiler >= 0.5 ? max(1, rows(renderer + tiler) - rows(renderer)) : 0
        return Column(renderer: min(rows(renderer), GPUArt.grid.rows - tilerCells), tiler: tilerCells)
    }

    /// One column for each part of the minute. Time without readings stays empty.
    static func columns(renderer: [MinuteCurve.Point], tiler: [MinuteCurve.Point]) -> [Column] {
        let count = GPUArt.grid.columns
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

enum GPULive {
    @MainActor
    static func draw(_ columns: [GPUReading.Column], with painter: Painter) {
        let grid = GPUArt.grid
        let renderer = CGMutablePath(), tiler = CGMutablePath()
        for (index, column) in columns.prefix(grid.columns).enumerated() {
            for row in 0..<min(grid.rows, column.renderer + column.tiler) {
                let cell = grid.cell((grid.rows - 1 - row) * grid.columns + index)
                (row < column.renderer ? renderer : tiler).addPath(Painter.rounded(cell.rect, grid.cornerRadius))
            }
        }
        // From 50 and 20 to 138 on the board, whose drawing begins 8 pt inside the screen.
        let top = GPUArt.screen.minY + 8
        painter.cells(renderer, stops: CutawayPalette.gpuRendererCells(dark: painter.isDark), top: top + 50, bottom: top + 138)
        painter.cells(tiler, stops: CutawayPalette.gpuTilerCells(dark: painter.isDark), top: top + 20, bottom: top + 138)
    }
}

// MARK: - Picture

struct GPUPicture: View {
    /// Nil until the first reading.
    let reading: GPUReading?
    var problem: String?
    var height: CGFloat = Cutaway.Size.panelHeight
    var cache: PictureCache = .shared

    private let colors = Cutaway.colors(for: GPUArt.destination)
    private var hasReading: Bool { problem == nil && reading?.percent != nil }

    var body: some View {
        LayeredPicture(
            art: GPUArt(screens: reading?.screens), size: CGSize(width: Cutaway.Size.panelWidth, height: height),
            ground: colors.base, cache: cache
        ) {
            ZStack(alignment: .topLeading) {
                PictureHeadline(
                    title: "GPU", number: hasReading ? reading?.percent.map(ChipReading.whole) : nil, unit: "%",
                    text: sentence, destination: GPUArt.destination)
                    .accessibilitySortPriority(10)
                PictureLiveLayer(reading: hasReading ? reading?.columns ?? [] : [], area: GPUArt.liveArea, draw: GPULive.draw)
                    .pictured(GPUArt.liveArea)
                    .accessibilityHidden(true)
                step(.tiler, "Tiler", "sorts shapes", percent: hasReading ? reading?.tiler : nil).accessibilitySortPriority(9)
                step(.renderer, "Renderer", "fills pixels", percent: hasReading ? reading?.renderer : nil).accessibilitySortPriority(8)
                display.accessibilitySortPriority(7)
                fact("Power", hasReading ? reading?.watts.map { String(format: "%.1f W", $0) } : nil, x: 22, width: 104).accessibilitySortPriority(6)
                fact("Temperature", reading?.temperature, x: 129.5, width: 126).accessibilitySortPriority(5)
                fact("Memory", reading?.memory, x: 258.5, width: 147).accessibilitySortPriority(4)
            }
            .frame(width: Cutaway.Size.panelWidth, height: height, alignment: .topLeading)
            // In reading order; by itself SwiftUI starts at the bottom.
            .accessibilityElement(children: .contain)
        }
    }

    private var sentence: String {
        if let problem { return "No GPU reading. \(problem)" }
        guard let reading else { return "Taking the first reading." }
        return reading.sentence ?? "No GPU reading. macOS is not reporting it right now."
    }

    private func step(_ step: GPUArt.Step, _ name: String, _ note: String, percent: Double?) -> some View {
        let value = percent.map { ChipReading.whole($0) + "%" } ?? "—"
        return HStack(spacing: 0) {
            label(name, note, indent: 14)
            Spacer(minLength: 0)
            // "100%" is a little smaller, or it does not fit beside "Renderer".
            Text(value).pictured(value.count > 3 ? Cutaway.Typography.bodyStrong : Cutaway.Typography.stepNumber)
                .foregroundStyle(colors.text).fixedSize()
        }
        .lineLimit(1)
        .padding(.horizontal, 13)
        .pictured(GPUArt.place(step), alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(note), \(percent.map { ChipReading.whole($0) + " percent" } ?? "no reading")")
    }

    private var display: some View {
        let count = reading?.screens
        let note = count.map { $0 == 1 ? "1 screen" : "\($0) screens" } ?? "—"
        return label("Display", note, indent: 0)
            .padding(.leading, 13)
            .pictured(GPUArt.place(.display), alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Display, \(count == nil ? "no reading" : note)")
    }

    private func label(_ name: String, _ note: String, indent: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).pictured(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 16).padding(.leading, indent)
            Text(note).pictured(Cutaway.Typography.stepNote).foregroundStyle(colors.secondTextOnLight).frame(height: 16).offset(y: 1)
        }
        .fixedSize()
    }

    private func fact(_ name: String, _ value: String?, x: CGFloat, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).pictured(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight).frame(height: 17)
            Text(value ?? "—").pictured(Cutaway.Typography.coreNumber).foregroundStyle(colors.text).frame(height: 21)
        }
        .lineLimit(1)
        .pictured(CGRect(x: x, y: 298, width: width, height: 38))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value ?? "no reading")")
    }
}

// MARK: - Gallery

#if DEBUG
extension GalleryPart {
    static let gpu: GalleryPart = {
        // The board's own minute.
        let renderer = [17, 16, 15.1, 14.9, 15.8, 17.1, 18.5, 19.9, 22, 25, 29, 33.3, 36.8, 37.7, 34.8, 29.9, 25, 21.6, 19.8, 19.2, 19, 19]
        let tiler = [5.4, 5.3, 5.2, 5, 4.8, 4.6, 4.4, 4.2, 4, 3.6, 3.2, 2.7, 2.4, 2.7, 3.7, 5.1, 6.3, 7.2, 7.7, 7.9, 8, 8]
        func steady(_ value: Double) -> [Double] { Array(repeating: value, count: 22) }
        return GalleryPart(
            name: "gpu", destination: GPUArt.destination, size: CGSize(width: Cutaway.Size.panelWidth, height: GPUArt.height),
            cases: [
                gpuCase("board", percent: 22, renderer: renderer, tiler: tiler, watts: 4.6),
                gpuCase("0", percent: 0, renderer: steady(0), tiler: steady(0), watts: 0),
                gpuCase("50", percent: 50, renderer: steady(44), tiler: steady(12), watts: 12.4),
                gpuCase("100", percent: 100, renderer: steady(100), tiler: steady(38), watts: 38.2),
                gpuCase("missing", board: "A-GPU-Missing", percent: nil, renderer: [], tiler: [], watts: nil),
            ])
    }()

    private static func gpuCase(
        _ name: String, board: String = "A-GPU", percent: Double?, renderer: [Double], tiler: [Double], watts: Double?
    ) -> GalleryCase {
        let columns = zip(renderer, tiler).map { GPUReading.column(renderer: $0, tiler: $1) }
        let reading = GPUReading(
            percent: percent, renderer: renderer.last, tiler: tiler.last, columns: columns, watts: watts, temperature: "51°",
            memory: "2.1 of 27 GB", screens: 2,
            sentence: PanelSentences.gpu(GPUSample(utilization: percent, powerWatts: watts)).map { "\($0) Below is the last minute." })
        var texts = GalleryText.headline(hasReading: percent != nil)
        for step in GPUArt.Step.allCases {
            let place = GPUArt.place(step)
            texts.append(.init(name: "\(step)", rect: CGRect(x: place.minX + 13, y: place.minY + 9, width: 74, height: 16), color: \.text))
            texts.append(.init(name: "\(step) note", rect: CGRect(x: place.minX + 13, y: place.minY + 26, width: 74, height: 16), color: \.secondTextOnLight))
            if step != .display { texts.append(.init(name: "\(step) number", rect: CGRect(x: place.maxX - 56, y: place.minY + 14, width: 44, height: 22), color: \.text)) }
        }
        for (fact, x, width) in [("power", 21.0, 70.0), ("temperature", 128.5, 80), ("memory", 257.5, 110)] {
            texts.append(.init(name: fact, rect: CGRect(x: x, y: 298, width: width, height: 17), color: \.secondTextOnLight))
            texts.append(.init(name: "\(fact) number", rect: CGRect(x: x, y: 315, width: width, height: 21), color: \.text))
        }
        return GalleryCase(
            name: name, board: board,
            picture: { AnyView(GPUPicture(reading: reading, height: GPUArt.height, cache: $0)) },
            ground: {
                GPUArt(screens: 2).drawBack($0)
                GPULive.draw(columns, with: $0)
            },
            texts: texts)
    }
}
#endif
