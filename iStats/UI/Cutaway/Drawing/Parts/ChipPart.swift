import Combine
import SwiftUI
import iStatsCore

/// The CPU picture: one frosted pane with a clear cell per core, each filled by its own last minute.
/// Measures are those of the board `A-CPU`.
struct ChipArt: PictureArt {
    static let destination = PanelDestination.category(.cpu)
    /// The selected core below the pane, with its margins. It goes first on a low screen.
    private static let detailHeight: CGFloat = 44

    let cores: CoreArrangement
    let pane: CGRect

    init(cores: CoreArrangement, stage: PictureStage) {
        self.cores = cores
        pane = Self.pane(in: stage)
    }

    static func showsDetail(in stage: PictureStage) -> Bool { stage.height - 124 - detailHeight >= 190 }

    static func pane(in stage: PictureStage) -> CGRect {
        let room = stage.height - 124 - (showsDetail(in: stage) ? detailHeight : 8)
        return CGRect(x: 14, y: 124, width: CoreArrangement.paneWidth, height: min(room, CoreArrangement.paneHeight))
    }

    var id: String {
        "cpu" + cores.clusters.map { "-\($0.group.rawValue)\($0.coreCount)" }.joined()
    }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        painter.card(pane, radius: Cutaway.Radius.picture, of: Self.destination)
        let color = CutawayPalette.cpuCoreCell(dark: painter.isDark)
        for index in 0..<cores.coreCount {
            guard let cell = cores.cell(ofCore: index) else { continue }
            painter.cell(cell.rect.offsetBy(dx: pane.minX, dy: pane.minY), radius: cores.cornerRadius, color: color)
        }
    }
}

extension CellGrid.Cell {
    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

extension CoreArrangement {
    var cornerRadius: CGFloat { clusters.first?.grid.cornerRadius ?? 0 }

    func name(ofCore index: Int) -> String {
        switch group(ofCore: index) {
        case .efficiency: return "Efficiency core \(index + 1)"
        case .performance: return "Performance core \(index + 1)"
        default: return "Core \(index + 1)"
        }
    }

    func shortName(ofCore index: Int) -> String {
        switch group(ofCore: index) {
        case .efficiency: return "E\(index + 1)"
        case .performance: return "P\(index + 1)"
        default: return "\(index + 1)"
        }
    }
}

// MARK: - Reading

/// What the live layer shows. Two equal readings draw nothing.
struct ChipReading: Equatable {
    struct Core: Equatable {
        let percent: Double
        let minute: [MinuteCurve.Point]
    }

    let cores: [Core]
    var layout: CoreArrangement
    let totalPercent: Double
    let efficiencyPercent: Double?
    let performancePercent: Double?
    let efficiencyClockHz: UInt64?
    let performanceClockHz: UInt64?
    let sentence: String?
}

extension ChipReading {
    /// The app at the top of the list, and what the whole Mac used over the same seconds, if that is known.
    struct Busiest: Equatable {
        let name: String
        let cpuPercent: Double
        let total: Double?
    }

    /// - Parameter history: Oldest first, the newest being `sample`.
    init(sample: Sample<CPUSample>, history: [Sample<CPUSample>], busiest: Busiest? = nil) {
        let cpu = sample.value
        let recent = history.filter {
            let age = sample.timestamp.timeIntervalSince($0.timestamp)
            return age >= 0 && age <= MinuteCurve.seconds && $0.value.perCore.count == cpu.perCore.count
        }
        cores = cpu.perCore.indices.map { index in
            Core(percent: cpu.perCore[index], minute: MinuteCurve.points(recent.map {
                (secondsAgo: sample.timestamp.timeIntervalSince($0.timestamp), value: $0.value.perCore[index])
            }))
        }
        layout = CoreArrangement(
            coreCount: cpu.perCore.count, efficiencyCores: cpu.efficiencyCoreCount, performanceCores: cpu.performanceCoreCount)
        totalPercent = cpu.totalUsage
        efficiencyPercent = cpu.efficiencyUsage
        performancePercent = cpu.performanceUsage
        efficiencyClockHz = cpu.efficiencyClockHz
        performanceClockHz = cpu.performanceClockHz
        sentence = PanelSentences.cpu(cpu, busiest: busiest.map { ($0.name, $0.cpuPercent) }, total: busiest?.total)
    }

    func detail(ofCore index: Int) -> String {
        "\(Self.whole(cores[index].percent))% busy" + (clock(ofCore: index).map { " at " + $0 } ?? "")
    }

    /// The clock of its cluster, the only one macOS reports.
    func clock(ofCore index: Int) -> String? {
        switch layout.group(ofCore: index) {
        case .efficiency: return efficiencyClockHz.map(Self.clock)
        case .performance: return performanceClockHz.map(Self.clock)
        default: return nil
        }
    }

    static func clock(_ hertz: UInt64) -> String { String(format: "%.1f GHz", Double(hertz) / 1e9) }

    static func whole(_ percent: Double) -> String {
        percent.isFinite ? String(Int(min(max(percent, 0), 100).rounded())) : "—"
    }
}

/// Follows the processor readings and nothing else: the coordinator announces every category, and each announcement
/// would make the picture work.
@MainActor
final class ChipFeed: ObservableObject {
    @Published private(set) var reading: ChipReading?
    /// The cores of this Mac, only read while there is no reading to tell.
    @Published private(set) var waitingLayout = CoreArrangement(coreCount: 0)

    private let coordinator: MetricsCoordinator
    private var subscriptions: Set<AnyCancellable> = []
    private var latest: Sample<CPUSample>?
    private var tones = AppTones()
    /// The first of the busiest apps below the picture, and what all of the Mac used over the same seconds.
    private var busiest: ChipReading.Busiest?
    private var isSeen = true

    init(coordinator: MetricsCoordinator) {
        self.coordinator = coordinator
        coordinator.$latestCPU.sink { [weak self] in
            self?.latest = $0
            self?.update()
        }.store(in: &subscriptions)
        // Used with the next processor reading, so that both change in one drawing.
        coordinator.$latestProcesses.sink { [weak self] in
            guard let self else { return }
            let isFirst = busiest == nil
            busiest = $0.flatMap { self.findBusiest(at: $0.timestamp) } ?? $0?.value.topCPU.first.map { .init(name: $0.name, cpuPercent: $0.cpuPercent, total: nil) }
            // An opened panel names the app at once. This changes the sentence only, not the picture.
            if isFirst, busiest != nil { update() }
        }.store(in: &subscriptions)
        if coordinator.latestCPU == nil {
            Task { [weak self] in
                let topology = await Task.detached { try? HostProcessorInfoProvider().cpuTopology() }.value
                guard let self, reading == nil, let topology else { return }
                waitingLayout = CoreArrangement(
                    coreCount: topology.efficiencyCount + topology.performanceCount,
                    efficiencyCores: topology.efficiencyCount, performanceCores: topology.performanceCount)
            }
        }
    }

    /// While nobody can see the panel it keeps its last picture, and catches up at once afterwards.
    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
    }

    private func findBusiest(at date: Date) -> ChipReading.Busiest? {
        guard let stack = CPUMinute.stack(coordinator, interval: coordinator.preferencesStore.refreshInterval, tones: &tones, at: date),
              let now = stack.moments.last, let first = coordinator.rankBusiest(stack).first,
              let index = stack.layers.firstIndex(where: { $0.id == first })
        else { return nil }
        return .init(name: stack.layers[index].name, cpuPercent: now.values[index], total: now.total)
    }

    private func update() {
        guard isSeen, let latest, !latest.value.perCore.isEmpty else { return }
        let next = ChipReading(sample: latest, history: coordinator.cpuHistory, busiest: busiest)
        if next != reading { reading = next }
    }
}

// MARK: - Live layer

/// The last minute in each core and the selected cell, drawn into one small image per reading that a Core Animation
/// layer shows. Measured in 10.2: a SwiftUI `Canvas` took about 110 MB more memory, and a layer with a mask per core
/// took more GPU time than empty glass with 24 cores.
struct CoreMinutes: NSViewRepresentable {
    let reading: ChipReading
    let selected: Int
    var isPaused = false

    func makeNSView(context: Context) -> LayerView { LayerView() }
    func updateNSView(_ view: LayerView, context: Context) {
        view.show(reading, selected: selected, isDark: context.environment.colorScheme == .dark, isPaused: isPaused)
    }

    static let gradientTop = 22.0

    /// Closed along the bottom of the cell. With labels, a full core ends below them.
    static func area(_ points: [MinuteCurve.Point], in cell: CellGrid.Cell, showsLabels: Bool) -> Path? {
        let room = cell.height - (showsLabels ? 22 : 4)
        let segments = LiveChartMath.smoothSegments(points: points.map {
            .init(x: cell.x + $0.x * cell.width, y: cell.maxY - min(1, max(0, $0.value) / 100) * room)
        })
        guard let first = segments.first, let last = segments.last else { return nil }
        var path = Path()
        path.move(to: CGPoint(x: first.start.x, y: cell.maxY))
        path.addLine(to: CGPoint(x: first.start.x, y: first.start.y))
        path.addSegments(segments)
        path.addLine(to: CGPoint(x: last.end.x, y: cell.maxY))
        path.closeSubpath()
        return path
    }

    /// Old readings step back behind the names and numbers (`pauseInit` in `part5.js`).
    static func pausedStrength(isDark: Bool) -> Double { isDark ? 0.36 : 0.34 }

    static func draw(_ reading: ChipReading, selected: Int, isPaused: Bool = false, with painter: Painter) {
        let context = painter.context, layout = reading.layout, radius = layout.cornerRadius
        let stops = CutawayPalette.cpuCoreFill(dark: painter.isDark)
        let chosen = layout.cell(ofCore: selected)
        if let chosen {
            context.addPath(Painter.rounded(chosen.rect, radius))
            context.setFillColor(Finish.whiteOver(
                CutawayPalette.cpuCoreCell(dark: painter.isDark), toLookLike: CutawayPalette.selectedCPUCoreCell(dark: painter.isDark)).cgColor)
            context.fillPath()
        }
        for (index, core) in reading.cores.enumerated() {
            let strength = Finish.coreStrength(percent: core.percent) * (isPaused ? pausedStrength(isDark: painter.isDark) : 1)
            guard let cell = layout.cell(ofCore: index),
                  let area = area(core.minute, in: cell, showsLabels: layout.showsLabels)
            else { continue }
            // A core at 0% leaves an empty shape, for which `cells` draws nothing.
            painter.cells(
                area.cgPath.intersection(Painter.rounded(cell.rect, radius)),
                stops: stops.map { (position: $0.position, color: $0.color.withAlpha($0.color.alpha * strength)) },
                top: cell.y + gradientTop, bottom: cell.maxY)
        }
        if let chosen {
            // 1.25 pt inside the cell, as on the board.
            context.addPath(Painter.rounded(chosen.rect.insetBy(dx: 0.625, dy: 0.625), radius - 0.625))
            context.setLineWidth(1.25)
            context.setStrokeColor(CutawayPalette.selectedCPUCoreRing(dark: painter.isDark).cgColor)
            context.strokePath()
        }
    }

    final class LayerView: NSView {
        private struct Shown: Equatable {
            let cores: [ChipReading.Core]
            let layout: CoreArrangement
            let selected: Int
            let isDark: Bool
            let isPaused: Bool
            let size: CGSize
            let scale: CGFloat
        }

        private var latest: (reading: ChipReading, selected: Int, isDark: Bool, isPaused: Bool)?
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

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refresh() }
        override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); refresh() }

        override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); refresh() }

        func show(_ reading: ChipReading, selected: Int, isDark: Bool, isPaused: Bool) {
            latest = (reading, selected, isDark, isPaused)
            refresh()
        }

        private func refresh() {
            guard let scale = window?.backingScaleFactor, let (reading, selected, isDark, isPaused) = latest,
                  bounds.width > 0, bounds.height > 0 else { return }
            let next = Shown(
                cores: reading.cores, layout: reading.layout, selected: selected, isDark: isDark, isPaused: isPaused,
                size: bounds.size, scale: scale)
            guard next != shown else { return }
            shown = next
            changeCount += 1
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contentsScale = scale
            layer?.contents = Painter.image(size: bounds.size, scale: scale, isDark: isDark, isOpaque: false) {
                CoreMinutes.draw(reading, selected: selected, isPaused: isPaused, with: $0)
            }
            CATransaction.commit()
        }
    }
}

extension Path {
    mutating func addSegments(_ segments: [LiveChartMath.CubicSegment]) {
        for segment in segments {
            addCurve(
                to: CGPoint(x: segment.end.x, y: segment.end.y),
                control1: CGPoint(x: segment.control1.x, y: segment.control1.y),
                control2: CGPoint(x: segment.control2.x, y: segment.control2.y)
            )
        }
    }
}

// MARK: - Picture

struct ChipPicture: View {
    /// Nil until the first reading.
    let reading: ChipReading?
    /// The cells to show without a reading.
    var waitingLayout = CoreArrangement(coreCount: 0)
    var stage = PictureStage.full(ChipArt.destination)
    @Binding var selected: Int
    var cache: PictureCache = .shared

    /// The arrow keys, after a click on a core or with the Tab key.
    @State private var keys = ChipKeys.Focus()

    private let colors = Cutaway.colors(for: ChipArt.destination)
    private var hasReading: Bool { reading != nil && stage.moment != .first }

    var body: some View {
        let pane = ChipArt.pane(in: stage)
        let layout = (reading?.layout ?? waitingLayout).fitting(paneHeight: pane.height)
        LayeredPicture(art: ChipArt(cores: layout, stage: stage), size: stage.size, ground: colors.base, cache: cache) {
            ZStack(alignment: .topLeading) {
                PictureHeadline(
                    stage: stage, number: reading.map { ChipReading.whole($0.totalPercent) }, unit: "%", sentence: reading?.sentence,
                    spokenValue: reading.map { "CPU, \(ChipReading.whole($0.totalPercent)) percent" })
                    .accessibilitySortPriority(1_000)
                if stage.showsDrawing {
                    if let reading = shown(layout) {
                        CoreMinutes(reading: reading, selected: selected, isPaused: stage.moment == .paused)
                            .place(pane).accessibilityHidden(true)
                    }
                    ChipKeys(layout: layout, selected: selected, isOn: shown(layout) != nil, focus: keys) { selected = $0 }.place(pane)
                    cores(layout, shown(layout)).place(pane)
                    if let reading = shown(layout), ChipArt.showsDetail(in: stage) { detail(reading) }
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
        }
    }

    private func shown(_ layout: CoreArrangement) -> ChipReading? {
        guard case .missing = stage.moment else {
            var reading = hasReading ? reading : nil
            reading?.layout = layout
            return reading
        }
        return nil
    }

    // MARK: Cores

    private func cores(_ layout: CoreArrangement, _ reading: ChipReading?) -> some View {
        ZStack(alignment: .topLeading) {
            // In the order in which VoiceOver reads them: the name of a group, its cores, then the next group.
            ForEach(layout.clusters, id: \.group) { cluster in
                clusterTitle(cluster, layout, reading)
                ForEach(cluster.firstCore..<cluster.firstCore + cluster.coreCount, id: \.self) { index in
                    if let cell = layout.cell(ofCore: index) { self.cell(index, cell, layout, reading) }
                }
            }
        }
    }

    private func cell(_ index: Int, _ cell: CellGrid.Cell, _ layout: CoreArrangement, _ reading: ChipReading?) -> some View {
        CoreCell(
            name: layout.showsLabels ? layout.shortName(ofCore: index) : nil,
            fullName: layout.name(ofCore: index),
            percent: reading.map { ChipReading.whole($0.cores[index].percent) },
            isTall: cell.height > 60, isNarrow: cell.width < 60, isSelected: reading != nil && index == selected,
            clock: index == selected ? reading?.clock(ofCore: index) : nil, saysMore: !layout.showsLabels || !ChipArt.showsDetail(in: stage)
        ) {
            selected = index
            keys.take()
        }
        .equatable()
        .place(cell.rect)
    }

    private func clusterTitle(_ cluster: CoreArrangement.Cluster, _ layout: CoreArrangement, _ reading: ChipReading?) -> some View {
        let (title, percent): (String, Double?) = switch cluster.group {
        case .efficiency: ("Efficiency", reading?.efficiencyPercent)
        case .performance: ("Performance", reading?.performancePercent)
        case .all: ("Cores", reading?.totalPercent)
        }
        // The boards end the last title at the edge of its cells, or 3 pt inside with small cells.
        let end = cluster.group == .efficiency ? 2.0 : layout.showsLabels ? 0 : 3
        return HStack(spacing: 0) {
            Text(title).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight)
            Spacer(minLength: 2)
            if reading != nil {
                Text((percent.map(ChipReading.whole) ?? "—") + "%")
                    .cutaway(Cutaway.Typography.smallStrong).foregroundStyle(colors.text)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .lineLimit(1)
        .place(CGRect(x: cluster.left + 2, y: 13, width: max(0, cluster.right - cluster.left - 2 - end), height: 18), alignment: .center)
        .accessibilityElement(children: .combine)
    }

    // MARK: Selected core

    @ViewBuilder
    private func detail(_ reading: ChipReading) -> some View {
        if reading.cores.indices.contains(selected) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(reading.layout.name(ofCore: selected)).cutaway(Cutaway.Typography.bodyStrong)
                        .foregroundStyle(colors.text).frame(height: 17)
                    Text(reading.detail(ofCore: selected)).cutaway(Cutaway.Typography.smallNumber)
                        .foregroundStyle(colors.secondTextOnLight).frame(height: 17)
                }
                Spacer(minLength: 0)
                MinuteLine(points: reading.cores[selected].minute)
                    .stroke(colors.accent, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
                    .frame(width: 150, height: 28)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .place(CGRect(x: 22, y: ChipArt.pane(in: stage).maxY + 6, width: 376, height: 36), alignment: .center)
        }
    }
}

/// The name and number of one core. Compares its text, so it stays untouched while the number stays the same.
private struct CoreCell: View, Equatable {
    let name: String?
    let fullName: String
    let percent: String?
    let isTall: Bool
    let isNarrow: Bool
    let isSelected: Bool
    /// Only of the selected core, so that the others stay untouched when it changes.
    let clock: String?
    /// Without the line below the picture, or a number in the cell, the pointer gets the words.
    let saysMore: Bool
    let select: () -> Void

    private static let nameColor = Color(nsColor: Cutaway.dynamic(
        light: CutawayPalette.cpuCoreName(dark: false), dark: CutawayPalette.cpuCoreName(dark: true)))

    nonisolated static func == (a: CoreCell, b: CoreCell) -> Bool {
        a.name == b.name && a.fullName == b.fullName && a.percent == b.percent && a.isTall == b.isTall && a.isNarrow == b.isNarrow && a.isSelected == b.isSelected
            && a.clock == b.clock && a.saysMore == b.saysMore
    }

    private func words(unit: String) -> String {
        guard let percent else { return "\(fullName), no reading" }
        let speed = clock.map { " at \($0)" } ?? ""
        return "\(fullName), \(percent)\(unit)\(speed)"
    }

    var body: some View {
        let colors = Cutaway.colors(for: ChipArt.destination)
        Button(action: select) {
            HStack(alignment: .top, spacing: 0) {
                if let name {
                    Text(name).cutaway(Cutaway.Typography.smallest).foregroundStyle(Self.nameColor).frame(height: 16)
                    Spacer(minLength: 0)
                    Text(percent ?? "")
                        .cutaway(isTall ? Cutaway.Typography.coreNumber : Cutaway.Typography.coreNumberSmall)
                        .foregroundStyle(colors.text)
                        .frame(height: isTall ? 20 : 16)
                }
            }
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, isNarrow ? 5 : 8)
            .padding(.vertical, isTall ? 6 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // One stop for the Tab key is enough for all cores; the arrow keys go from one to the next.
        .focusable(false)
        // Without a number in the cell, pointing at it is enough.
        .onHover { if $0, name == nil { select() } }
        .help(saysMore && percent != nil ? words(unit: "%") : "")
        .accessibilityLabel(words(unit: " percent"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Takes the arrow keys for the chip. Until it has the focus they belong to the panel, which changes tabs with them.
struct ChipKeys: NSViewRepresentable {
    @MainActor
    final class Focus {
        fileprivate weak var view: KeyView?
        /// After a click. The selected cell shows where the keys go, so there is no second ring around it.
        func take() {
            guard let view, view.window?.firstResponder !== view else { return }
            view.focusRingType = .none
            view.window?.makeFirstResponder(view)
        }
    }

    let layout: CoreArrangement
    let selected: Int
    let isOn: Bool
    let focus: Focus
    let select: (Int) -> Void

    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) {
        focus.view = view
        view.keys = self
        view.noteFocusRingMaskChanged()
    }

    final class KeyView: NSView {
        var keys: ChipKeys?

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { keys?.isOn == true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        // VoiceOver has the cells themselves.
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
            // At the edge the key does nothing, so that it never changes the tab by surprise.
            if let next = keys.layout.neighbor(ofCore: keys.selected, toward: direction) { keys.select(next) }
        }

        override func resignFirstResponder() -> Bool {
            focusRingType = .default
            return super.resignFirstResponder()
        }

        override var focusRingMaskBounds: NSRect { keys?.layout.cell(ofCore: keys?.selected ?? 0)?.rect ?? .zero }
        override func drawFocusRingMask() {
            let radius = keys?.layout.cornerRadius ?? 0
            NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: radius, yRadius: radius).fill()
        }
    }
}

/// The last minute of one core as a line, from 0 to 100%.
private struct MinuteLine: Shape {
    let points: [MinuteCurve.Point]

    func path(in rect: CGRect) -> Path {
        let segments = LiveChartMath.smoothSegments(points: points.map {
            .init(x: rect.minX + $0.x * rect.width, y: rect.maxY - 1 - min(1, max(0, $0.value) / 100) * (rect.height - 2))
        })
        var path = Path()
        guard let first = segments.first else { return path }
        path.move(to: CGPoint(x: first.start.x, y: first.start.y))
        path.addSegments(segments)
        return path
    }
}

// MARK: - In the panel

/// The CPU picture on real readings, in the place the frame gives it.
struct ChipPanelPicture: View {
    let stage: PictureStage
    @StateObject private var feed: ChipFeed
    @State private var selected = 0
    private let coordinator: MetricsCoordinator

    init(stage: PictureStage, coordinator: MetricsCoordinator) {
        self.stage = stage
        self.coordinator = coordinator
        _feed = StateObject(wrappedValue: ChipFeed(coordinator: coordinator))
    }

    var body: some View {
        ChipPicture(reading: feed.reading, waitingLayout: feed.waitingLayout, stage: stage, selected: $selected)
            .background(WindowSight { feed.setSeen($0) })
            // Names the busiest app.
            .onAppear { coordinator.startProcessDemand() }
            .onDisappear { coordinator.stopProcessDemand() }
    }
}
