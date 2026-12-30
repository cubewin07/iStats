import Combine
import SwiftUI
import iStatsCore

/// The CPU picture: one frosted pane with a clear cell per core, each filled by its own last minute.
/// Measures are those of the board `A-CPU`.
struct ChipArt: PictureArt {
    static let destination = PanelDestination.category(.cpu)
    static let pane = CGRect(x: 14, y: 124, width: CoreArrangement.paneWidth, height: CoreArrangement.paneHeight)

    let cores: CoreArrangement

    var id: String {
        "cpu" + cores.clusters.map { "-\($0.group.rawValue)\($0.coreCount)" }.joined()
    }

    func drawBack(_ painter: Painter) {
        painter.light(of: Self.destination, height: Cutaway.Size.panelHeight)
        painter.card(Self.pane, radius: Cutaway.Radius.picture, of: Self.destination)
        let color = CutawayPalette.cpuCoreCell(dark: painter.isDark)
        for index in 0..<cores.coreCount {
            guard let cell = cores.cell(ofCore: index) else { continue }
            painter.cell(cell.rect.offsetBy(dx: Self.pane.minX, dy: Self.pane.minY), radius: cores.cornerRadius, color: color)
        }
    }
}

extension CellGrid.Cell {
    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

extension CoreArrangement {
    var cornerRadius: CGFloat { clusters.first?.grid.cornerRadius ?? 0 }
}

// MARK: - Reading

/// What the live layer shows. Two equal readings draw nothing.
struct ChipReading: Equatable {
    struct Core: Equatable {
        let percent: Double
        let minute: [MinuteCurve.Point]
    }

    let cores: [Core]
    let layout: CoreArrangement
    let totalPercent: Double
    let efficiencyPercent: Double?
    let performancePercent: Double?
    let efficiencyClockHz: UInt64?
    let performanceClockHz: UInt64?
    let sentence: String?
}

extension ChipReading {
    /// - Parameter history: Oldest first, the newest being `sample`.
    init(sample: Sample<CPUSample>, history: [Sample<CPUSample>], busiest: (name: String, cpuPercent: Double)? = nil) {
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
        sentence = PanelSentences.cpu(cpu, busiest: busiest)
    }

    func name(ofCore index: Int) -> String {
        switch layout.group(ofCore: index) {
        case .efficiency: return "Efficiency core \(index + 1)"
        case .performance: return "Performance core \(index + 1)"
        default: return "Core \(index + 1)"
        }
    }

    func shortName(ofCore index: Int) -> String {
        switch layout.group(ofCore: index) {
        case .efficiency: return "E\(index + 1)"
        case .performance: return "P\(index + 1)"
        default: return "\(index + 1)"
        }
    }

    func detail(ofCore index: Int) -> String {
        let clock: UInt64?
        switch layout.group(ofCore: index) {
        case .efficiency: clock = efficiencyClockHz
        case .performance: clock = performanceClockHz
        default: clock = nil
        }
        let busy = "\(Self.whole(cores[index].percent))% busy"
        return clock.map { busy + String(format: " at %.1f GHz", Double($0) / 1e9) } ?? busy
    }

    static func whole(_ percent: Double) -> String {
        percent.isFinite ? String(Int(min(max(percent, 0), 100).rounded())) : "—"
    }
}

/// Follows the processor readings and nothing else: the coordinator announces every category, and each announcement
/// would make the picture work.
@MainActor
final class ChipFeed: ObservableObject {
    @Published private(set) var reading: ChipReading?
    @Published private(set) var problem: String?

    private let coordinator: MetricsCoordinator
    private var subscriptions: Set<AnyCancellable> = []
    private var latest: Sample<CPUSample>?
    private var busiest: (name: String, cpuPercent: Double)?
    private var isSeen = true

    init(coordinator: MetricsCoordinator) {
        self.coordinator = coordinator
        coordinator.$latestCPU.sink { [weak self] in
            self?.latest = $0
            self?.update()
        }.store(in: &subscriptions)
        // Used with the next processor reading, so that both change in one drawing.
        coordinator.$latestProcesses.sink { [weak self] in
            self?.busiest = $0?.value.apps.max { $0.cpuPercent < $1.cpuPercent }.map { ($0.name, $0.cpuPercent) }
                ?? $0?.value.topCPU.first.map { ($0.name, $0.cpuPercent) }
        }.store(in: &subscriptions)
        coordinator.$categoryAvailability.map { availability -> String? in
            guard case .unavailable(let reason)? = availability[.cpu] else { return nil }
            return reason
        }.removeDuplicates().sink { [weak self] in
            if self?.problem != $0 { self?.problem = $0 }
        }.store(in: &subscriptions)
    }

    /// While nobody can see the panel it keeps its last picture, and catches up at once afterwards.
    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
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

    func makeNSView(context: Context) -> LayerView { LayerView() }
    func updateNSView(_ view: LayerView, context: Context) {
        view.show(reading, selected: selected, isDark: context.environment.colorScheme == .dark)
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

    static func draw(_ reading: ChipReading, selected: Int, with painter: Painter) {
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
            let strength = Finish.coreStrength(percent: core.percent)
            guard let cell = layout.cell(ofCore: index),
                  let area = area(core.minute, in: cell, showsLabels: layout.showsLabels),
                  let gradient = Painter.gradient(stops.map { ($0.position, $0.color.withAlpha($0.color.alpha * strength)) })
            else { continue }
            context.saveGState()
            context.addPath(area.cgPath.intersection(Painter.rounded(cell.rect, radius)))
            context.clip()
            context.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: cell.y + gradientTop), end: CGPoint(x: 0, y: cell.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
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
            let scale: CGFloat
        }

        private var latest: (reading: ChipReading, selected: Int, isDark: Bool)?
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

        func show(_ reading: ChipReading, selected: Int, isDark: Bool) {
            latest = (reading, selected, isDark)
            refresh()
        }

        private func refresh() {
            guard let scale = window?.backingScaleFactor, let (reading, selected, isDark) = latest else { return }
            let next = Shown(cores: reading.cores, layout: reading.layout, selected: selected, isDark: isDark, scale: scale)
            guard next != shown else { return }
            shown = next
            changeCount += 1
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contentsScale = scale
            layer?.contents = Painter.image(size: ChipArt.pane.size, scale: scale, isDark: isDark, isOpaque: false) {
                CoreMinutes.draw(reading, selected: selected, with: $0)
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
    var problem: String?
    @Binding var selected: Int
    var height: CGFloat = Cutaway.Size.panelHeight
    var cache: PictureCache = .shared

    private let colors = Cutaway.colors(for: ChipArt.destination)

    var body: some View {
        LayeredPicture(
            art: ChipArt(cores: reading?.layout ?? CoreArrangement(coreCount: 0)),
            size: CGSize(width: Cutaway.Size.panelWidth, height: height), ground: colors.base, cache: cache
        ) {
            ZStack(alignment: .topLeading) {
                headline
                if let reading {
                    CoreMinutes(reading: reading, selected: selected).place(ChipArt.pane).accessibilityHidden(true)
                    cores(reading)
                    detail(reading)
                }
            }
            .frame(width: Cutaway.Size.panelWidth, height: height, alignment: .topLeading)
        }
    }

    // MARK: Headline

    private var headline: some View {
        let lines = Self.lines(problem ?? reading?.sentence ?? "Taking the first reading.")
        return HStack(alignment: .bottom, spacing: 15) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(problem == nil ? reading.map { ChipReading.whole($0.totalPercent) } ?? "—" : "—")
                    .cutaway(Cutaway.Typography.mainNumber)
                    .foregroundStyle(colors.text)
                Text("%")
                    .cutaway(Cutaway.Typography.mainUnitSymbol)
                    .foregroundStyle(colors.secondTextOnLight)
            }
            .fixedSize()
            .frame(height: 62)
            .padding(.leading, -2)
            .offset(y: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("CPU, \(reading.map { ChipReading.whole($0.totalPercent) } ?? "no reading") percent")
            // A long name may take both lines. Better one whole sentence than two that are cut off.
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(lines.first).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text).frame(height: 19)
                    if let second = lines.second {
                        Text(second).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnLight).frame(height: 19)
                    }
                }
                .lineLimit(1)
                Text(lines.first).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.text)
                    .lineLimit(2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 3)
        }
        .place(CGRect(x: 22, y: 48, width: 378, height: 60), alignment: .bottomLeading)
    }

    /// The first sentence is the loud line.
    static func lines(_ text: String) -> (first: String, second: String?) {
        guard let end = text.range(of: ". ") else { return (text, nil) }
        return (String(text[..<end.lowerBound]) + ".", String(text[end.upperBound...]))
    }

    // MARK: Cores

    private func cores(_ reading: ChipReading) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(reading.layout.clusters, id: \.group) { cluster in
                clusterTitle(cluster, reading)
            }
            ForEach(reading.cores.indices, id: \.self) { index in
                if let cell = reading.layout.cell(ofCore: index) {
                    CoreCell(
                        name: reading.layout.showsLabels ? reading.shortName(ofCore: index) : nil,
                        fullName: reading.name(ofCore: index),
                        percent: ChipReading.whole(reading.cores[index].percent),
                        isTall: cell.height > 60, isSelected: index == selected
                    ) { selected = index }
                    .equatable()
                    .place(cell.rect)
                }
            }
        }
        .place(ChipArt.pane)
    }

    private func clusterTitle(_ cluster: CoreArrangement.Cluster, _ reading: ChipReading) -> some View {
        let (title, percent): (String, Double?) = switch cluster.group {
        case .efficiency: ("Efficiency", reading.efficiencyPercent)
        case .performance: ("Performance", reading.performancePercent)
        case .all: ("Cores", reading.totalPercent)
        }
        // The boards end the last title at the edge of its cells, or 3 pt inside with small cells.
        let end = cluster.group == .efficiency ? 2.0 : reading.layout.showsLabels ? 0 : 3
        return HStack(spacing: 0) {
            Text(title).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnLight)
            Spacer(minLength: 2)
            Text((percent.map(ChipReading.whole) ?? "—") + "%")
                .cutaway(Cutaway.Typography.smallStrong).foregroundStyle(colors.text)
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
                    Text(reading.name(ofCore: selected)).cutaway(Cutaway.Typography.bodyStrong)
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
            .place(CGRect(x: 22, y: 346, width: 376, height: 36), alignment: .center)
        }
    }
}

/// The name and number of one core. Compares its text, so it stays untouched while the number stays the same.
private struct CoreCell: View, Equatable {
    let name: String?
    let fullName: String
    let percent: String
    let isTall: Bool
    let isSelected: Bool
    let select: () -> Void

    private static let nameColor = Color(nsColor: Cutaway.dynamic(
        light: CutawayPalette.cpuCoreName(dark: false), dark: CutawayPalette.cpuCoreName(dark: true)))

    nonisolated static func == (a: CoreCell, b: CoreCell) -> Bool {
        a.name == b.name && a.fullName == b.fullName && a.percent == b.percent && a.isTall == b.isTall && a.isSelected == b.isSelected
    }

    var body: some View {
        let colors = Cutaway.colors(for: ChipArt.destination)
        Button(action: select) {
            HStack(alignment: .top, spacing: 0) {
                if let name {
                    Text(name).cutaway(Cutaway.Typography.smallest).foregroundStyle(Self.nameColor).frame(height: 16)
                    Spacer(minLength: 0)
                    Text(percent)
                        .cutaway(isTall ? Cutaway.Typography.coreNumber : Cutaway.Typography.coreNumberSmall)
                        .foregroundStyle(colors.text)
                        .frame(height: isTall ? 20 : 16)
                }
            }
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, isTall ? 6 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Without a number in the cell, pointing at it is enough.
        .onHover { if $0, name == nil { select() } }
        .accessibilityLabel("\(fullName), \(percent) percent")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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

private extension View {
    /// At a fixed place, counted from the top left like the boards.
    func place(_ rect: CGRect, alignment: Alignment = .topLeading) -> some View {
        frame(width: rect.width, height: rect.height, alignment: alignment).offset(x: rect.minX, y: rect.minY)
    }
}

private extension Text {
    func cutaway(_ style: Cutaway.Typography.Style) -> Text { font(style.font).tracking(style.tracking) }
}

// MARK: - In the panel

/// The CPU picture on real readings. Tabs, cards and bottom bar follow in 10.9 and 10.12.
struct ChipPanel: View {
    @StateObject private var feed: ChipFeed
    @State private var selected = 0
    private let coordinator: MetricsCoordinator

    init(coordinator: MetricsCoordinator) {
        self.coordinator = coordinator
        _feed = StateObject(wrappedValue: ChipFeed(coordinator: coordinator))
    }

    var body: some View {
        ChipPicture(reading: feed.reading, problem: feed.problem, selected: $selected)
            .background(WindowSight { feed.setSeen($0) })
            // Names the busiest app.
            .onAppear { coordinator.startProcessDemand() }
            .onDisappear { coordinator.stopProcessDemand() }
    }
}
