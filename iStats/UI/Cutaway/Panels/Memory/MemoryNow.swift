import SwiftUI
import iStatsCore

/// An hour of memory pressure, and the apps that fill the memory, as on the board `A-Memory`.
struct MemoryNow: View {
    let moment: PictureStage.Moment
    private let coordinator: MetricsCoordinator
    @StateObject private var feed: MemoryNowFeed
    /// Kept, not watched: only AppKit numbers and the chart's own line follow it.
    @State private var scrub: ChartScrub

    init(moment: PictureStage.Moment, coordinator: MetricsCoordinator, scrub: ChartScrub = ChartScrub()) {
        self.moment = moment
        self.coordinator = coordinator
        _scrub = State(initialValue: scrub)
        _feed = StateObject(wrappedValue: MemoryNowFeed(coordinator: coordinator))
    }

    static let title = "Pressure"

    private static let destination = MemoryCards.destination

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if let hour = feed.hour { pressure(hour) }
            filling
        }
        .background(WindowSight { feed.setSeen($0) })
        .onAppear {
            coordinator.startProcessDemand()
            AppIconCache.shared.startDemand()
        }
        .onDisappear {
            AppIconCache.shared.stopDemand()
            coordinator.stopProcessDemand()
        }
    }

    private func pressure(_ hour: MemoryHour) -> some View {
        PanelCard(destination: Self.destination, title: Self.title, term: .memoryPressure) {
            PressureLine(
                destination: Self.destination, points: hour.points, tight: hour.tight, longestGap: MemoryHour.longestGap, end: hour.end,
                name: "Memory in use", caption: hour.caption, scrub: scrub)
                .overlay(alignment: .topTrailing) {
                    // On the line of the title. It says what the line is, and its value under the pointer.
                    ChartNumbers(destination: Self.destination, spacing: 6, parts: { Self.note(hour, at: $0) }, scrub: scrub, isTrailing: true)
                        .frame(width: 200, height: 22).offset(y: -26)
                }
        }
    }

    static func note(_ hour: MemoryHour, at moment: TimeInterval?) -> [ChartNumbers.Part] {
        guard let moment else { return [.init(text: "Last hour", style: Cutaway.Typography.small, isQuiet: true)] }
        let value = HistorySeries.near(moment, in: hour.points).min { abs($0.timestamp - moment) < abs($1.timestamp - moment) }
            .flatMap { abs($0.timestamp - moment) <= MemoryHour.longestGap / 2 ? $0.value : nil }
        return [
            .init(text: ChartText.ago(hour.end - moment), style: Cutaway.Typography.smallNumber, isQuiet: true),
            .init(text: value.map { "\(Int($0.rounded()))%" } ?? "—", style: Cutaway.Typography.appValue, isQuiet: false),
        ]
    }

    private var filling: some View {
        PanelCard(destination: Self.destination, title: "What is filling it", note: feed.filling.map { "Apps, \($0.total)" }) {
            if let filling = feed.filling {
                MemoryBlocks(filling: filling).equatable()
                Text(filling.sentence).cutaway(Cutaway.Typography.small).boardLines(2)
                    .foregroundStyle(Cutaway.colors(for: Self.destination).secondTextOnCard)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            } else {
                let colors = Cutaway.colors(for: Self.destination)
                RoundedRectangle(cornerRadius: Cutaway.Radius.memoryBlock, style: .circular).fill(colors.track)
                    .frame(height: MemoryFilling.size.height)
                    .overlay {
                        Text(moment == .paused ? "Paused before the apps were read." : "Reading the apps…")
                            .cutaway(Cutaway.Typography.body).foregroundStyle(colors.text)
                    }
            }
        }
    }
}

/// The apps, each as large as the memory it uses. One image lies below all of them.
private struct MemoryBlocks: View, Equatable {
    let filling: MemoryFilling
    @Environment(\.isChartPaused) private var isPaused

    nonisolated static func == (a: Self, b: Self) -> Bool { a.filling == b.filling }

    /// What the image shows. Icons and text lie above it.
    struct Shown: Hashable {
        struct Block: Hashable {
            let frame: CGRect
            /// Nil for all others.
            let tone: Int?
        }

        let blocks: [Block]
        let line: [ChartPoint]
        let end: TimeInterval
        let isPaused: Bool
    }

    var body: some View {
        let shown = Shown(
            blocks: filling.blocks.enumerated().map { .init(frame: $1.frame, tone: $1.isOthers ? nil : $0) }, line: filling.line,
            // Without a line the time changes nothing.
            end: filling.line.isEmpty ? 0 : filling.end, isPaused: isPaused)
        ZStack(alignment: .topLeading) {
            PictureLiveLayer(reading: shown, area: CGRect(origin: .zero, size: MemoryFilling.size), draw: Self.draw)
                .accessibilityHidden(true)
            ForEach(Array(filling.blocks.enumerated()), id: \.element.id) { index, block in
                MemoryBlock(block: block, place: index).place(block.frame).accessibilitySortPriority(Double(filling.blocks.count - index))
            }
        }
        .frame(width: MemoryFilling.size.width, height: MemoryFilling.size.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }

    static func draw(_ shown: Shown, _ painter: Painter) {
        func faded(_ stops: [Painter.Stop]) -> [Painter.Stop] {
            shown.isPaused ? stops.map { ($0.position, $0.color.saturated(by: CutawayPalette.pausedCardSaturation)) } : stops
        }
        for (index, block) in shown.blocks.enumerated() {
            let path = Painter.rounded(block.frame, Cutaway.Radius.memoryBlock)
            let stops = block.tone.map { CutawayPalette.memoryBlock($0, dark: painter.isDark) } ?? CutawayPalette.otherMemoryBlock(dark: painter.isDark)
            painter.fill(path, faded(stops), in: block.frame, degrees: 165)
            if index == 0, !shown.line.isEmpty { painter.within(path) { drawLine(shown, in: block.frame, painter) } }
            painter.stroke(Painter.rounded(block.frame.insetBy(dx: 0.25, dy: 0.25), Cutaway.Radius.memoryBlock - 0.25), CutawayPalette.memoryBlockEdge, width: 0.5)
        }
    }

    /// The last hour of the largest app, along the lower edge of its block.
    private static func drawLine(_ shown: Shown, in block: CGRect, _ painter: Painter) {
        let values = shown.line.map(\.value)
        guard let low = values.min(), let high = values.max(), high > 0 else { return }
        // About as high as on the board. The line tells its shape, and the number above it the amount.
        let plot = ChartPlot(
            start: shown.end - 3600, end: shown.end, maximum: high * 1.23, minimum: min(low * 0.9, high * 0.48),
            rect: CGRect(x: block.minX, y: block.maxY - 44, width: block.width, height: 44))
        for run in SmoothCurve(points: shown.line, longestGap: HistorySeries.longestMinuteGap).runs {
            painter.fillDown(plot.area(run), CutawayPalette.memoryBlockArea)
            painter.stroke(plot.line(run), CutawayPalette.memoryBlockLine, width: 1.5)
        }
    }
}

/// Icon, name and amount of one app, and how much it has grown. Opens the app card.
private struct MemoryBlock: View {
    let block: MemoryFilling.Block
    let place: Int

    @Environment(\.openApp) private var openApp
    @Environment(\.openTab) private var openTab
    @Environment(\.isChartPaused) private var isPaused
    @State private var isPointedAt = false

    var body: some View {
        Button { if block.isOthers { openTab(.apps) } else { openApp(block.id) } } label: {
            content
                .foregroundStyle(Color(PaletteContrast.white))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: block.isLow ? .leading : .topLeading)
                .overlay(alignment: block.isLow ? .trailing : .topTrailing) { badge }
                .background {
                    RoundedRectangle(cornerRadius: Cutaway.Radius.memoryBlock, style: .circular)
                        .fill(isPointedAt ? Color(CutawayPalette.memoryBlockHover) : .clear)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isPointedAt = $0 }
        .help(block.growth ?? "\(block.name), \(block.value)")
        .accessibilityLabel(["\(block.name), \(block.value)", block.growth].compactMap { $0 }.joined(separator: ". "))
        .accessibilityHint(block.isOthers ? "Shows all apps" : "Shows details")
    }

    /// In a low block the icon stands beside the words. It gives way to a badge or to a name that would be cut.
    private var showsIcon: Bool {
        guard block.isLow else { return true }
        if block.badge != nil, block.frame.width < 144 { return false }
        let room = block.frame.width - 2 * 10 - 20 - 8
        return Cutaway.Typography.small.width(of: block.name) <= room
    }

    @ViewBuilder
    private var content: some View {
        if block.isLow {
            HStack(spacing: 8) {
                if showsIcon { icon }
                words
            }
            .padding(.horizontal, 10)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                icon
                words
            }
            .padding(EdgeInsets(top: 10, leading: 11, bottom: 0, trailing: 8))
        }
    }

    private var icon: some View {
        Group {
            if block.isOthers { AppIcon(.everythingElse, side: 20) } else { AppIcon(path: block.path, isSystem: block.isSystem, side: 20) }
        }
        .saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1)
    }

    private var words: some View {
        let numbers = Cutaway.Typography.blockNumbers
        // All others are never the largest thing to say.
        let style = block.isOthers ? numbers[numbers.count - 1] : numbers[min(place, numbers.count - 1)]
        return VStack(alignment: .leading, spacing: 0) {
            Text(block.name).cutaway(Cutaway.Typography.small).truncationMode(.tail).frame(height: 15)
            Text(block.value).cutaway(style).minimumScaleFactor(0.8).frame(height: style.size + 4)
        }
        .lineLimit(1)
    }

    @ViewBuilder
    private var badge: some View {
        if let text = block.badge {
            Text(text).cutaway(Cutaway.Typography.smallNumberStrong).foregroundStyle(Color(CutawayPalette.growthBadgeText)).fixedSize()
                .padding(.horizontal, block.isLow ? 6 : 8).frame(height: 20)
                .background(Capsule(style: .circular).fill(Color(CutawayPalette.growthBadge)))
                .saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1)
                .padding(EdgeInsets(top: block.isLow ? 0 : 10, leading: 0, bottom: 0, trailing: block.isLow ? 6 : 9))
        }
    }
}
