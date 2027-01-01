import SwiftUI
import iStatsCore

/// The busiest apps of the last minute, as on the board `A-CPU`. Pointing at the chart takes the rows to that moment.
struct CPUNow: View {
    let moment: PictureStage.Moment
    private let coordinator: MetricsCoordinator
    @StateObject private var feed: CPUMinuteFeed
    /// Kept, not watched: only AppKit numbers and the chart's own line follow it.
    @State private var scrub: ChartScrub

    init(moment: PictureStage.Moment, coordinator: MetricsCoordinator, preferences: PreferencesStore, scrub: ChartScrub = ChartScrub()) {
        self.moment = moment
        self.coordinator = coordinator
        _scrub = State(initialValue: scrub)
        _feed = StateObject(wrappedValue: CPUMinuteFeed(coordinator: coordinator, preferences: preferences))
    }

    static let title = "Busiest apps, last minute"

    var body: some View {
        PanelCard(destination: CPUCards.destination, title: Self.title, term: .cpuUsage, note: "100% is one core") {
            if let minute = feed.minute {
                VStack(spacing: 0) {
                    StackedMinute(
                        destination: CPUCards.destination, layers: minute.layers.map { .init(name: $0.name, ink: $0.ink) }, moments: minute.drawn,
                        longestGap: CPUMinute.longestGap, maximum: minute.maximum, end: minute.moments.last?.timestamp,
                        name: "CPU use of the apps", format: Self.text, scrub: scrub)
                    ForEach(Array(minute.rows.enumerated()), id: \.element.id) { index, row in
                        CPUAppRow(row: row, index: index, minute: minute, scrub: scrub)
                    }
                }
            } else {
                WaitingShapes(destination: CPUCards.destination)
                    .overlay(alignment: .top) {
                        Text(moment == .paused ? "Paused before the apps were read." : "Reading the apps…")
                            .cutaway(Cutaway.Typography.body).foregroundStyle(Cutaway.colors(for: CPUCards.destination).text)
                            .frame(height: StackedMinute.size.height)
                    }
            }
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

    static func text(_ percent: Double) -> String { AppText.value(percent, of: .cpu) }
}

/// One app: what it is on the left, and on the right its use with the change since a minute ago.
struct CPUAppRow: View {
    let row: CPUMinute.Row
    let index: Int
    let minute: CPUMinute
    let scrub: ChartScrub

    @Environment(\.openApp) private var openApp
    @Environment(\.openTab) private var openTab
    @Environment(\.isChartPaused) private var isPaused
    @State private var isPointedAt = false

    /// "−100" and "1,200%" beside each other.
    private static let valueWidth: CGFloat = 92

    var body: some View {
        let colors = Cutaway.colors(for: CPUCards.destination)
        Button { if row.isEverythingElse { openTab(.apps) } else { openApp(row.id) } } label: {
            HStack(spacing: 9) {
                ChartInkDot(ink: row.ink, destination: CPUCards.destination)
                Group {
                    if row.isEverythingElse { AppIcon(.everythingElse, side: 20) } else { AppIcon(path: row.path, isSystem: row.isSystem, side: 20) }
                }
                .saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.name).cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(colors.text).truncationMode(.tail)
                    if let note = row.note {
                        Text(note).cutaway(Cutaway.Typography.smallNumber).foregroundStyle(colors.secondTextOnCard).layoutPriority(1)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                ChartNumbers(
                    destination: CPUCards.destination, spacing: 8, parts: { Self.parts(minute, index, at: $0) }, scrub: scrub, isTrailing: true)
                    .frame(width: Self.valueWidth)
            }
            .frame(height: 29)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .circular).fill(isPointedAt ? colors.track : .clear).padding(.horizontal, -6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isPointedAt = $0 }
        .help(help)
        .accessibilityLabel(spoken)
        .accessibilityHint(row.isEverythingElse ? "Shows all apps" : "Shows details")
    }

    /// The change belongs to now, so it leaves while another moment is on show.
    static func parts(_ minute: CPUMinute, _ index: Int, at moment: TimeInterval?) -> [ChartNumbers.Part] {
        let value = ChartNumbers.Part(
            text: minute.value(index, at: moment).map(CPUNow.text) ?? "—", style: Cutaway.Typography.rowValue, isQuiet: false)
        guard moment == nil, let change = minute.change(index) else { return [value] }
        return [.init(text: change > 0 ? "+\(change)" : "−\(-change)", style: Cutaway.Typography.smallNumber, isQuiet: true), value]
    }

    private var change: String? {
        minute.change(index).map { "\(abs($0)) \($0 > 0 ? "more" : "less") than a minute ago" }
    }
    private var help: String { [row.name, change].compactMap { $0 }.joined(separator: ", ") }
    private var spoken: String {
        [row.name, row.note, minute.value(index, at: nil).map(CPUNow.text), change].compactMap { $0 }.joined(separator: ", ")
    }
}
