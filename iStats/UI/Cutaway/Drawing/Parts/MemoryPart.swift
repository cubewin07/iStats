import SwiftUI
import iStatsCore

/// The memory picture: four frosted packages with cells by kind. Measures are those of the board `A-Memory`.
struct MemoryArt: PictureArt {
    static let destination = PanelDestination.category(.memory)

    let stage: PictureStage

    let id = "memory"

    /// On a low screen the name and the amount of a kind share one line.
    var isLow: Bool { stage.scale < 0.8 }

    /// Packages and kinds: everything that a reading changes, apart from text.
    var liveArea: CGRect { stage.rect(CGRect(x: 14, y: 124, width: 392, height: 194)).integral }

    func package(_ index: Int) -> CGRect {
        stage.rect(CGRect(x: 14 + CGFloat(index) * 99.75, y: 124, width: 92.75, height: 92.75))
    }

    /// 36 cells in one package: six by six, or nine by four in a flat one, so that they stay almost square.
    func grid(ofPackage index: Int) -> CellGrid {
        let isFlat = package(index).height < 70
        let frame = package(index).insetBy(dx: 10, dy: isFlat ? 8 : 10)
        return CellGrid(
            x: frame.minX, y: frame.minY, width: frame.width, height: frame.height,
            columns: isFlat ? 9 : 6, rows: isFlat ? 4 : 6, gapX: isFlat ? 2 : 2.5, gapY: isFlat ? 2 : 2.5, cornerRadius: isFlat ? 2.2 : 4)
    }

    /// The button of a kind. The sixth place says how much there is in total.
    func place(_ index: Int) -> CGRect {
        let column = index % 3, y = 233 + CGFloat(index / 3) * 44
        let x: CGFloat, width: CGFloat
        if isLow {
            // In one line "Compressed" needs the most room.
            (x, width) = [(14, 122), (138, 116), (256, 150)][column]
        } else {
            (x, width) = (14 + CGFloat(column) * (386.0 / 3 + 3), 386.0 / 3)
        }
        return stage.rect(CGRect(x: x, y: y, width: width, height: 41))
    }

    /// From the left of a place to its dot. The text follows 19 or 17 pt later.
    var dotInset: CGFloat { isLow ? 6 : 10 }
    var textInset: CGFloat { isLow ? 23 : 29 }

    var showAll: CGRect {
        let place = place(5), height = min(30, place.height)
        return CGRect(x: place.minX.rounded() + 8, y: place.midY - height / 2, width: 80, height: height)
    }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        for index in 0..<MemoryCells.packageCount {
            painter.card(painter.snapped(package(index)), radius: min(22, package(index).height * 0.35), of: Self.destination)
        }
    }

    /// The dots lie over the light behind a selected kind.
    var hasFront: Bool { true }

    func drawFront(_ painter: Painter) {
        for (index, kind) in MemoryCells.Kind.allCases.enumerated() {
            let place = place(index)
            let dot = painter.snapped(CGRect(x: place.minX + dotInset, y: place.midY - 5, width: 10, height: 10))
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
        // Nothing at all, beside amounts in GB.
        guard bytes > 0 else { return ("0", "GB") }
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
    let isPaused: Bool

    init(counts: [Int], selected: MemoryCells.Kind?, isPaused: Bool = false) {
        self.counts = counts
        self.selected = counts.isEmpty ? nil : selected
        self.isPaused = isPaused
    }

    func draw(_ art: MemoryArt, with painter: Painter) {
        if let selected, let index = MemoryCells.Kind.allCases.firstIndex(of: selected) {
            painter.cell(painter.snapped(art.place(index)), radius: 14, color: CutawayPalette.selectedMemoryKind(dark: painter.isDark))
            painter.cell(painter.snapped(art.showAll), radius: 15, color: CutawayPalette.Skin(for: MemoryArt.destination, dark: painter.isDark).selectedTab)
        }
        painter.dimmed(if: isPaused) { drawCells(art, with: painter) }
    }

    private func drawCells(_ art: MemoryArt, with painter: Painter) {
        let kinds = zip(MemoryCells.Kind.allCases, counts).flatMap { Array(repeating: $0, count: $1) }
        for package in 0..<MemoryCells.packageCount {
            let grid = art.grid(ofPackage: package)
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
                    let opacity = selected == nil || selected == kind ? 1 : CutawayPalette.quietMemoryOpacity
                    let stops = CutawayPalette.memoryCell(kind, dark: painter.isDark).map {
                        (position: $0.position, color: $0.color.withAlpha($0.color.alpha * opacity))
                    }
                    painter.cells(path, stops: stops, top: frame.minY, bottom: frame.maxY)
                }
            }
        }
    }
}

// MARK: - Picture

struct MemoryPicture: View {
    /// Nil until the first reading.
    let reading: MemoryReading?
    var stage = PictureStage.full(MemoryArt.destination)
    /// The other kinds turn down. Nil shows all alike.
    @Binding var selected: MemoryCells.Kind?
    var cache: PictureCache = .shared

    /// The arrow keys, after a click on a kind or with the Tab key.
    @State private var keys = MemoryKeys.Focus()

    private let colors = Cutaway.colors(for: MemoryArt.destination)
    private var art: MemoryArt { MemoryArt(stage: stage) }

    /// Nothing while waiting or without access, whatever was read before.
    private var shown: MemoryReading? {
        switch stage.moment {
        case .live, .paused: return reading
        case .first, .missing: return nil
        }
    }

    private var live: MemoryLive {
        MemoryLive(counts: shown?.cells?.parts.map(\.cells) ?? [], selected: selected, isPaused: stage.moment == .paused)
    }

    var body: some View {
        let used = reading.map { MemoryReading.parts($0.used) }
        LayeredPicture(art: art, size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                PictureHeadline(
                    stage: stage, number: used?.number, unit: used?.unit ?? "GB", sentence: reading?.sentence,
                    spokenValue: used.map { "Memory, \($0.number) \($0.unit)" })
                    .accessibilitySortPriority(10)
                if stage.showsDrawing {
                    PictureLiveLayer(reading: live, area: art.liveArea) { [art] in $0.draw(art, with: $1) }
                        .place(art.liveArea).accessibilityHidden(true)
                    MemoryKeys(art: art, selected: live.selected, isOn: shown?.cells != nil, focus: keys) { selected = $0 }
                        .frame(width: stage.size.width, height: stage.size.height)
                    ForEach(Array(MemoryCells.Kind.allCases.enumerated()), id: \.element) { index, kind in
                        self.kind(kind).place(art.place(index)).accessibilitySortPriority(Double(9 - index))
                    }
                    if live.selected != nil {
                        Button { selected = nil } label: {
                            Text("Show all").cutaway(Cutaway.Typography.smallStrong).foregroundStyle(colors.text)
                                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .place(art.showAll)
                    } else {
                        row("In total", shown.map { MemoryReading.text($0.total, digits: 0) }).place(art.place(5))
                    }
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
            // In reading order; by itself SwiftUI may start at the bottom.
            .accessibilityElement(children: .contain)
        }
    }

    private func kind(_ kind: MemoryCells.Kind) -> some View {
        let isSelected = live.selected == kind
        return Button {
            guard shown?.cells != nil else { return }
            selected = isSelected ? nil : kind
            keys.take()
        } label: {
            row(art.isLow && kind == .cached ? "Cached" : MemoryReading.name(kind), shown?.cells?[kind].map { MemoryReading.text($0.bytes) },
                isStrong: art.isLow && isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// - Parameter isStrong: On a low screen a selected kind lies over brighter light, where the second colour is too weak.
    private func row(_ name: String, _ amount: String?, isStrong: Bool = false) -> some View {
        let layout = art.isLow ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        return layout {
            Text(name).cutaway(Cutaway.Typography.small).foregroundStyle(isStrong ? colors.text : colors.secondTextOnLight).frame(height: 15)
            Text(amount ?? (stage.moment == .first ? "" : "—")).cutaway(Cutaway.Typography.bodyStrong).monospacedDigit()
                .foregroundStyle(colors.text).frame(height: 15)
        }
        .lineLimit(1)
        .padding(.leading, art.textInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(amount ?? "no reading")")
    }
}

// MARK: - Keys

/// Takes the arrow keys for the kinds of memory. Until it has the focus they belong to the panel, which changes tabs
/// with them. The sixth place, "In total" and "Show all", stands for all kinds alike.
struct MemoryKeys: NSViewRepresentable {
    @MainActor
    final class Focus {
        fileprivate weak var view: KeyView?
        /// After a click. The light behind the kind shows where the keys go, so there is no second ring around it.
        func take() {
            guard let view, view.window?.firstResponder !== view else { return }
            view.focusRingType = .none
            view.window?.makeFirstResponder(view)
        }
    }

    let art: MemoryArt
    let selected: MemoryCells.Kind?
    let isOn: Bool
    let focus: Focus
    let select: (MemoryCells.Kind?) -> Void

    private static let columns = 3

    /// The place an arrow key leads to. Nil at the edge, where the key does nothing, so that it never changes the tab by
    /// surprise.
    static func place(from place: Int, toward direction: CoreArrangement.Direction) -> Int? {
        let column = place % columns, row = place / columns
        switch direction {
        case .left: return column > 0 ? place - 1 : nil
        case .right: return column < columns - 1 ? place + 1 : nil
        case .up: return row > 0 ? place - columns : nil
        case .down: return row < 1 ? place + columns : nil
        }
    }

    fileprivate var place: Int { selected.flatMap(MemoryCells.Kind.allCases.firstIndex(of:)) ?? MemoryCells.Kind.allCases.count }

    fileprivate func move(_ direction: CoreArrangement.Direction) {
        // With nothing selected, the keys that lead nowhere begin at the first kind.
        guard let next = Self.place(from: place, toward: direction) ?? (selected == nil ? 0 : nil) else { return }
        select(MemoryCells.Kind.allCases.indices.contains(next) ? MemoryCells.Kind.allCases[next] : nil)
    }

    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) {
        focus.view = view
        view.keys = self
        view.noteFocusRingMaskChanged()
    }

    final class KeyView: NSView {
        fileprivate var keys: MemoryKeys?

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { keys?.isOn == true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        // VoiceOver has the kinds themselves.
        override func isAccessibilityElement() -> Bool { false }

        override func keyDown(with event: NSEvent) {
            let direction: CoreArrangement.Direction
            switch event.specialKey {
            case .leftArrow: direction = .left
            case .rightArrow: direction = .right
            case .upArrow: direction = .up
            case .downArrow: direction = .down
            default: return super.keyDown(with: event)
            }
            guard let keys, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
            keys.move(direction)
        }

        override func resignFirstResponder() -> Bool {
            focusRingType = .default
            return super.resignFirstResponder()
        }

        override var focusRingMaskBounds: NSRect { keys.map { $0.art.place($0.place) } ?? .zero }
        override func drawFocusRingMask() { NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 14, yRadius: 14).fill() }
    }
}

// MARK: - Gallery

#if DEBUG
extension GalleryPart {
    static let memory: GalleryPart = {
        let full = PictureStage.full(MemoryArt.destination)
        func reading(_ apps: Double, _ wired: Double, _ compressed: Double, _ cached: Double, _ free: Double, _ pressure: MemoryPressure = .normal) -> MemoryReading {
            func bytes(_ amount: Double) -> UInt64 { UInt64(amount * 1_073_741_824) }
            return MemoryReading(MemorySample(
                total: bytes(36), used: bytes(apps + wired + compressed), free: bytes(free), wired: bytes(wired), compressed: bytes(compressed),
                cached: bytes(cached), swapUsed: 0, pressure: pressure, appMemory: bytes(apps)))
        }
        let board = reading(15.8, 3.9, 3.7, 8.1, 4.5)
        return GalleryPart(
            name: "memory", destination: MemoryArt.destination, size: CGSize(width: full.size.width, height: full.height),
            cases: [
                memoryCase("board", board, full),
                memoryCase("0", reading(0, 0, 0, 0, 36), full),
                memoryCase("50", reading(12, 4, 2, 9, 9), full),
                memoryCase("100", reading(26, 5, 5, 0, 0, .critical), full),
                memoryCase("selected", board, full, selected: .compressed),
                memoryCase("missing", nil, full.with(.missing("No memory reading. macOS is not reporting it right now."))),
                memoryCase("first", nil, full.with(.first)),
                memoryCase("paused", board, full.with(.paused)),
                memoryCase("low", board, full.low(0.5)),
                memoryCase("low-selected", reading(26, 5, 5, 0, 0, .critical), full.low(0.5), selected: .compressed),
                memoryCase("lower", board, full.low(0.8)),
            ])
    }()

    private static func memoryCase(_ name: String, _ reading: MemoryReading?, _ stage: PictureStage, selected: MemoryCells.Kind? = nil) -> GalleryCase {
        let art = MemoryArt(stage: stage)
        let live = MemoryLive(counts: reading?.cells?.parts.map(\.cells) ?? [], selected: selected, isPaused: stage.moment == .paused)
        var texts = GalleryText.headline(hasReading: reading != nil && stage.moment != .paused)
        for index in 0..<6 where index < 5 || selected == nil {
            let place = art.place(index), x = place.minX + art.textInset - 1
            let kind = index < 5 ? MemoryReading.name(MemoryCells.Kind.allCases[index]) : "In total"
            if art.isLow {
                let line = CGRect(x: x, y: place.midY - 8, width: place.maxX - x, height: 16)
                texts.append(.init(name: kind, rect: line, color: index < 5 && MemoryCells.Kind.allCases[index] == selected ? \.text : \.secondTextOnLight))
                texts.append(.init(name: "\(kind) amount", rect: line, color: \.text))
            } else {
                texts.append(.init(name: kind, rect: CGRect(x: x, y: place.midY - 15.5, width: 84, height: 15), color: \.secondTextOnLight))
                texts.append(.init(name: "\(kind) amount", rect: CGRect(x: x, y: place.midY - 0.5, width: 60, height: 16), color: \.text))
            }
        }
        if selected != nil { texts.append(.init(name: "Show all", rect: art.showAll.insetBy(dx: 13, dy: (art.showAll.height - 18) / 2), color: \.text)) }
        var places = (0..<MemoryCells.packageCount).flatMap { art.grid(ofPackage: $0).cells.map(\.rect) }
        if let index = selected.flatMap(MemoryCells.Kind.allCases.firstIndex(of:)) { places += [art.place(index), art.showAll] }
        return GalleryCase(
            name: name, board: "A-Memory",
            picture: { cache in AnyView(MemoryPicture(reading: reading, stage: stage, selected: .constant(selected), cache: cache).onPanelLight(stage, cache)) },
            ground: {
                art.drawBack($0)
                live.draw(art, with: $0)
                art.drawFront($0)
            },
            fixed: {
                art.drawBack($0)
                art.drawFront($0)
            },
            places: places, texts: texts)
    }
}
#endif
