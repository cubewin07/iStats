import SwiftUI
import iStatsCore

/// The memory picture: four frosted packages with cells by kind. Measures are those of the board `A-Memory`.
struct MemoryArt: PictureArt {
    static let destination = PanelDestination.category(.memory)
    /// Height of the picture on the board, down to the tabs.
    static let height: CGFloat = 322
    /// Packages and kinds: everything that a reading changes, apart from text.
    static let liveArea = CGRect(x: 14, y: 124, width: 392, height: 194)

    static let id = "memory"
    var id: String { Self.id }

    static func package(_ index: Int) -> CGRect {
        CGRect(x: 14 + CGFloat(index) * 99.75, y: 124, width: 92.75, height: 92.75)
    }

    /// Six by six cells in one package.
    static func grid(ofPackage index: Int) -> CellGrid {
        let frame = package(index).insetBy(dx: 10, dy: 10)
        return CellGrid(
            x: frame.minX, y: frame.minY, width: frame.width, height: frame.height,
            columns: 6, rows: 6, gapX: 2.5, gapY: 2.5, cornerRadius: 4)
    }

    /// The button of a kind. The sixth place says how much there is in total.
    static func place(_ index: Int) -> CGRect {
        CGRect(x: 14 + CGFloat(index % 3) * (386.0 / 3 + 3), y: 233 + CGFloat(index / 3) * 44, width: 386.0 / 3, height: 41)
    }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        for index in 0..<MemoryCells.packageCount {
            painter.card(painter.snapped(Self.package(index)), radius: 22, of: Self.destination)
        }
    }

    /// The dots lie over the light behind a selected kind.
    var hasFront: Bool { true }

    func drawFront(_ painter: Painter) {
        for (index, kind) in MemoryCells.Kind.allCases.enumerated() {
            let place = Self.place(index)
            let dot = painter.snapped(CGRect(x: place.minX + 10, y: place.midY - 5, width: 10, height: 10))
            painter.cell(dot, radius: 5, color: CutawayPalette.memoryKind(kind, dark: painter.isDark))
            if kind == .free {
                painter.context.setStrokeColor(CutawayPalette.Skin(for: Self.destination, dark: painter.isDark).secondTextOnLight.cgColor)
                painter.context.setLineWidth(1.25)
                painter.context.strokeEllipse(in: dot.insetBy(dx: 0.625, dy: 0.625))
            }
        }
    }
}

// MARK: - Reading

/// What the picture shows. Two equal readings draw nothing.
struct MemoryReading: Equatable {
    /// Nil if macOS does not say how the memory is used: the packages stay empty.
    let cells: MemoryCells?
    let used: UInt64
    let total: UInt64
    let sentence: String?

    init(_ sample: MemorySample) {
        cells = MemoryCells(sample)
        used = sample.used
        total = sample.total
        sentence = PanelSentences.memory(sample)
    }

    static func name(_ kind: MemoryCells.Kind) -> String {
        switch kind {
        case .apps: return "Apps"
        case .wired: return "Wired"
        case .compressed: return "Compressed"
        case .cached: return "Cached files"
        case .free: return "Free"
        }
    }

    /// "15.8" and "GB". Memory is counted in units of 1024 and sold as GB.
    static func parts(_ bytes: UInt64, digits: Int? = nil) -> (number: String, unit: String) {
        let digits = digits ?? (bytes >= 1 << 30 ? 1 : 0)
        let text = Units.formatBytes(bytes, standard: .iec, fractionDigits: digits).replacingOccurrences(of: "iB", with: "B")
        let parts = text.split(separator: " ").map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : (text, "")
    }

    static func text(_ bytes: UInt64, digits: Int? = nil) -> String {
        let parts = parts(bytes, digits: digits)
        return "\(parts.number) \(parts.unit)"
    }
}

// MARK: - Live layer

/// The cells, and the light behind the selected kind.
struct MemoryLive: Hashable {
    /// Of each kind, in the order of `MemoryCells.Kind`. Empty without a reading.
    let counts: [Int]
    let selected: MemoryCells.Kind?

    init(counts: [Int], selected: MemoryCells.Kind?) {
        self.counts = counts
        self.selected = counts.isEmpty ? nil : selected
    }

    init(_ reading: MemoryReading?, selected: MemoryCells.Kind?) {
        self.init(counts: reading?.cells?.parts.map(\.cells) ?? [], selected: selected)
    }

    @MainActor
    static func draw(_ live: MemoryLive, with painter: Painter) {
        let kinds = zip(MemoryCells.Kind.allCases, live.counts).flatMap { Array(repeating: $0, count: $1) }
        for package in 0..<MemoryCells.packageCount {
            let grid = MemoryArt.grid(ofPackage: package)
            for row in 0..<grid.rows {
                // Cells of one kind in one row share their colours.
                var paths: [MemoryCells.Kind: CGMutablePath] = [:]
                var frame = CGRect.zero
                for column in 0..<grid.columns {
                    let index = row * grid.columns + column
                    let place = package * MemoryCells.cellsPerPackage + index
                    frame = painter.snapped(grid.cell(index).rect)
                    let kind = kinds.indices.contains(place) ? kinds[place] : .free
                    let path = paths[kind] ?? CGMutablePath()
                    path.addPath(Painter.rounded(frame, grid.cornerRadius))
                    paths[kind] = path
                }
                for (kind, path) in paths {
                    let opacity = live.selected == nil || live.selected == kind ? 1 : CutawayPalette.quietMemoryOpacity
                    let stops = CutawayPalette.memoryCell(kind, dark: painter.isDark).map {
                        (position: $0.position, color: $0.color.withAlpha($0.color.alpha * opacity))
                    }
                    painter.cells(path, stops: stops, top: frame.minY, bottom: frame.maxY)
                }
            }
        }
        if let selected = live.selected, let index = MemoryCells.Kind.allCases.firstIndex(of: selected) {
            painter.cell(painter.snapped(MemoryArt.place(index)), radius: 14, color: CutawayPalette.selectedMemoryKind(dark: painter.isDark))
            painter.cell(MemoryPicture.showAll, radius: 15, color: CutawayPalette.Skin(for: MemoryArt.destination, dark: painter.isDark).selectedTab)
        }
    }
}

// MARK: - Picture

struct MemoryPicture: View {
    /// Nil until the first reading.
    let reading: MemoryReading?
    var problem: String?
    /// The other kinds turn down. Nil shows all alike.
    @Binding var selected: MemoryCells.Kind?
    var height: CGFloat = Cutaway.Size.panelHeight
    var cache: PictureCache = .shared

    private let colors = Cutaway.colors(for: MemoryArt.destination)
    static let showAll = CGRect(x: MemoryArt.place(5).minX.rounded() + 8, y: MemoryArt.place(5).minY + 5, width: 80, height: 30)

    var body: some View {
        LayeredPicture(
            art: MemoryArt(), size: CGSize(width: Cutaway.Size.panelWidth, height: height), ground: colors.base, cache: cache
        ) {
            ZStack(alignment: .topLeading) {
                headline.accessibilitySortPriority(10)
                PictureLiveLayer(reading: MemoryLive(reading, selected: selected), area: MemoryArt.liveArea, draw: MemoryLive.draw)
                    .pictured(MemoryArt.liveArea).accessibilityHidden(true)
                ForEach(Array(MemoryCells.Kind.allCases.enumerated()), id: \.element) { index, kind in
                    self.kind(kind).pictured(MemoryArt.place(index)).accessibilitySortPriority(Double(9 - index))
                }
                if reading?.cells != nil, selected != nil {
                    Button { selected = nil } label: {
                        Text("Show all").pictured(Cutaway.Typography.smallStrong).foregroundStyle(colors.text)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pictured(Self.showAll)
                } else {
                    row("In total", reading.map { MemoryReading.text($0.total, digits: 0) } ?? "—").pictured(MemoryArt.place(5))
                }
            }
            .frame(width: Cutaway.Size.panelWidth, height: height, alignment: .topLeading)
            // In reading order; by itself SwiftUI starts at the bottom.
            .accessibilityElement(children: .contain)
        }
    }

    private var headline: some View {
        let used = problem == nil ? reading.map { MemoryReading.parts($0.used) } : nil
        return PictureHeadline(
            title: "Memory", number: used?.number, unit: used?.unit ?? "GB",
            text: problem.map { "No memory reading. \($0)" } ?? reading?.sentence ?? "Taking the first reading.",
            destination: MemoryArt.destination)
    }

    private func kind(_ kind: MemoryCells.Kind) -> some View {
        let isSelected = selected == kind
        return Button { if reading?.cells != nil { selected = isSelected ? nil : kind } } label: {
            row(MemoryReading.name(kind), reading?.cells?[kind].map { MemoryReading.text($0.bytes) } ?? "—")
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func row(_ name: String, _ amount: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).pictured(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight).frame(height: 15)
            Text(amount).pictured(Cutaway.Typography.bodyStrong).monospacedDigit().foregroundStyle(colors.text).frame(height: 15)
        }
        .lineLimit(1)
        .padding(.leading, 29)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(amount == "—" ? "no reading" : amount)")
    }
}

// MARK: - Shared with the GPU picture

/// A reading drawn into one small image that a Core Animation layer shows (measured in 10.2, see `CoreMinutes`).
/// Equal readings draw nothing.
struct PictureLiveLayer<Reading: Hashable>: NSViewRepresentable {
    let reading: Reading
    /// The part of the picture that the image covers.
    let area: CGRect
    /// Draws with the picture's own coordinates.
    let draw: @MainActor (Reading, Painter) -> Void

    func makeNSView(context: Context) -> PictureLiveView { PictureLiveView() }

    func updateNSView(_ view: PictureLiveView, context: Context) {
        let isDark = context.environment.colorScheme == .dark
        view.show(.init(reading: AnyHashable(reading), isDark: isDark, scale: context.environment.displayScale), size: area.size) { painter in
            painter.context.translateBy(x: -area.minX, y: -area.minY)
            draw(reading, painter)
        }
    }

}

final class PictureLiveView: NSView {
    struct Shown: Equatable {
        let reading: AnyHashable
        let isDark: Bool
        let scale: CGFloat
    }

    private var shown: Shown?
    /// How often this layer changed. Tests watch it.
    private(set) var changeCount = 0

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ next: Shown, size: CGSize, draw: (Painter) -> Void) {
        guard next != shown else { return }
        shown = next
        changeCount += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = next.scale
        layer?.contents = Painter.image(size: size, scale: next.scale, isDark: next.isDark, isOpaque: false, draw: draw)
        CATransaction.commit()
    }
}

/// The large number with one or two sentences beside it. The first sentence is the loud line.
struct PictureHeadline: View {
    nonisolated static let frame = CGRect(x: 22, y: 48, width: 378, height: 60)

    let title: String
    /// Nil without a reading.
    let number: String?
    let unit: String
    let text: String
    let destination: PanelDestination

    var body: some View {
        let colors = Cutaway.colors(for: destination), lines = ChipPicture.lines(text)
        HStack(alignment: .bottom, spacing: 15) {
            HStack(alignment: .firstTextBaseline, spacing: unit.count > 1 ? 6 : 2) {
                if let number {
                    Text(number).pictured(Cutaway.Typography.mainNumber).foregroundStyle(colors.text)
                    Text(unit).pictured(unit.count > 1 ? Cutaway.Typography.mainUnit : Cutaway.Typography.mainUnitSymbol)
                        .foregroundStyle(colors.secondTextOnLight)
                } else {
                    Text("—").pictured(Cutaway.Typography.mainNumber).fontWeight(.regular).foregroundStyle(colors.secondTextOnLight)
                }
            }
            .fixedSize()
            .frame(height: 62)
            .padding(.leading, -2)
            .offset(y: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(number.map { "\($0) \(unit == "%" ? "percent" : unit)" } ?? "no reading")")
            // Better one whole sentence on two lines than two that are cut off.
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(lines.first).pictured(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 19)
                    if let second = lines.second {
                        Text(second).pictured(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight).frame(height: 19)
                    }
                }
                .lineLimit(1)
                Text(lines.first).pictured(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text)
                    .lineLimit(2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 3)
        }
        .accessibilityElement(children: .contain)
        .pictured(Self.frame, alignment: .bottomLeading)
    }
}

extension View {
    /// At a fixed place, counted from the top left like the boards.
    func pictured(_ rect: CGRect, alignment: Alignment = .topLeading) -> some View {
        frame(width: rect.width, height: rect.height, alignment: alignment).offset(x: rect.minX, y: rect.minY)
    }
}

extension Text {
    func pictured(_ style: Cutaway.Typography.Style) -> Text { font(style.font).tracking(style.tracking) }
}

// MARK: - Gallery

#if DEBUG
extension PictureLiveView: CountedLiveLayer {}

extension GalleryPart {
    static let memory = GalleryPart(
        name: "memory", destination: MemoryArt.destination, size: CGSize(width: Cutaway.Size.panelWidth, height: MemoryArt.height),
        cases: [
            memoryCase("board", apps: 15.8, wired: 3.9, compressed: 3.7, cached: 8.1, free: 4.5),
            memoryCase("0", apps: 0, wired: 0, compressed: 0, cached: 0, free: 36),
            memoryCase("50", apps: 12, wired: 4, compressed: 2, cached: 9, free: 9),
            memoryCase("100", apps: 26, wired: 5, compressed: 5, cached: 0, free: 0, pressure: .critical),
            memoryCase("selected", apps: 15.8, wired: 3.9, compressed: 3.7, cached: 8.1, free: 4.5, selected: .compressed),
            memoryCase("missing", nil, problem: "macOS is not reporting it right now."),
        ])

    private static func memoryCase(
        _ name: String, apps: Double, wired: Double, compressed: Double, cached: Double, free: Double,
        pressure: MemoryPressure = .normal, selected: MemoryCells.Kind? = nil
    ) -> GalleryCase {
        func bytes(_ amount: Double) -> UInt64 { UInt64(amount * 1_073_741_824) }
        return memoryCase(name, MemoryReading(MemorySample(
            total: bytes(36), used: bytes(apps + wired + compressed), free: bytes(free), wired: bytes(wired), compressed: bytes(compressed),
            cached: bytes(cached), swapUsed: 0, pressure: pressure, appMemory: bytes(apps))), selected: selected)
    }

    private static func memoryCase(
        _ name: String, _ reading: MemoryReading?, problem: String? = nil, selected: MemoryCells.Kind? = nil
    ) -> GalleryCase {
        var texts = GalleryText.headline(hasReading: reading != nil)
        for index in 0..<6 where index < 5 || selected == nil {
            let place = MemoryArt.place(index)
            let kind = index < 5 ? MemoryReading.name(MemoryCells.Kind.allCases[index]) : "In total"
            texts.append(.init(name: kind, rect: CGRect(x: place.minX + 28, y: place.minY + 5, width: 84, height: 15), color: \.secondTextOnLight))
            texts.append(.init(name: "\(kind) amount", rect: CGRect(x: place.minX + 28, y: place.minY + 20, width: 60, height: 16), color: \.text))
        }
        if selected != nil { texts.append(.init(name: "Show all", rect: MemoryPicture.showAll.insetBy(dx: 13, dy: 6), color: \.text)) }
        return GalleryCase(
            name: name, board: "A-Memory",
            picture: { AnyView(MemoryPicture(reading: reading, problem: problem, selected: .constant(selected), height: MemoryArt.height, cache: $0)) },
            ground: {
                MemoryArt().drawBack($0)
                MemoryLive.draw(MemoryLive(reading, selected: selected), with: $0)
                MemoryArt().drawFront($0)
            },
            texts: texts)
    }
}

extension GalleryText {
    /// The number and the sentences of `PictureHeadline`. The sentences begin where the number ends, so both are
    /// measured over the whole line.
    static func headline(hasReading: Bool) -> [GalleryText] {
        let frame = PictureHeadline.frame
        let sentences = CGRect(x: frame.minX + 60, y: 66, width: frame.width - 60, height: 19)
        return [
            .init(name: "number", rect: CGRect(x: frame.minX - 2, y: 56, width: 190, height: 58), color: hasReading ? \.text : \.secondTextOnLight, isLarge: true),
            .init(name: "first sentence", rect: sentences, color: \.text),
            .init(name: "second sentence", rect: sentences.offsetBy(dx: 0, dy: 19), color: \.secondTextOnLight),
        ]
    }
}
#endif
