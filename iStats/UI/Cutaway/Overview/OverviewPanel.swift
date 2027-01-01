import SwiftUI
import iStatsCore

/// The opened Mac on real readings. A click on a part lets it grow into its panel.
struct OverviewPanelPicture: View {
    let stage: PictureStage
    @StateObject private var feed: OverviewFeed

    init(stage: PictureStage, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.stage = stage
        _feed = StateObject(wrappedValue: OverviewFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        let shown = feed.shown
        OverviewPicture(
            reading: shown.reading, family: shown.family, hasBattery: shown.hasBattery, fanCount: shown.fanCount, stage: stage,
            openFrom: { category, part in PanelController.shared.swap(to: .category(category), from: .overview, growingFrom: part) })
            .background(WindowSight { feed.setSeen($0) })
    }

    /// Where a category lies in the opened Mac, for the way back.
    @MainActor
    static func part(_ category: MetricCategory, panelHeight: CGFloat, coordinator: MetricsCoordinator) -> PanelMove.Part? {
        let hasBattery = coordinator.latestPower?.value.hasBattery ?? true
        let stage = PictureStage(
            for: .overview, tab: .overview, availableHeight: panelHeight, hasStrip: coordinator.isSamplingPaused, hasBattery: hasBattery)
        guard stage.showsDrawing else { return nil }
        let places = OverviewPlaces(
            coordinator.machine?.family ?? .unknown, hasBattery: hasBattery, fanCount: coordinator.latestFan?.value.fans.count, stage: stage)
        if category == .fan { return places.fans.first.map { .init(rect: $0.frame, radius: $0.radius) } }
        return places.pane(category).map { .init(rect: $0.rect, radius: $0.radius) }
    }
}

/// The sentence, and who is using what.
struct OverviewCards: View {
    let moment: PictureStage.Moment
    private let coordinator: MetricsCoordinator
    @StateObject private var sentence: OverviewSentenceFeed
    @StateObject private var apps: OverviewAppsFeed

    init(moment: PictureStage.Moment, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.moment = moment
        self.coordinator = coordinator
        _sentence = StateObject(wrappedValue: OverviewSentenceFeed(coordinator: coordinator, preferences: preferences))
        _apps = StateObject(wrappedValue: OverviewAppsFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        // While paused the bar above takes its place.
        if moment != .paused { OverviewSentence(sentence: sentence.sentence) }
        OverviewTable(feed: apps, moment: moment)
            .background(WindowSight {
                sentence.setSeen($0)
                apps.setSeen($0)
            })
            .onAppear {
                coordinator.startProcessDemand()
                AppIconCache.shared.startDemand()
            }
            .onDisappear {
                AppIconCache.shared.stopDemand()
                coordinator.stopProcessDemand()
            }
    }
}

/// Before the first reading.
struct OverviewWaiting: View {
    var body: some View {
        OverviewSentence(sentence: PanelSentences.overview(.init(), watching: [.cpu], waiting: [.cpu]))
        OverviewCard(moment: .first) { OverviewWaitingRows() }
    }
}

/// One sentence whose link opens the panel of a problem.
struct OverviewSentence: View {
    let sentence: PanelSentences.Overview

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let colors = Cutaway.colors(for: .overview)
        Text(text)
            .foregroundStyle(colors.text)
            .tint(Color(CutawayPalette.sentenceLink(dark: colorScheme == .dark)))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The board's lines are 20 pt high, 9 pt below the picture.
            .padding(EdgeInsets(top: 0.5, leading: 8, bottom: 1.5, trailing: 0))
            .environment(\.openURL, OpenURLAction { _ in
                open()
                return .handled
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sentence.text)
            .accessibilityAddTraits(sentence.category == nil ? .isStaticText : .isLink)
            .modifier(OpensForVoiceOver(isOn: sentence.category != nil, open: open))
    }

    /// Anything with an action is read as a button, also a sentence that leads nowhere.
    private struct OpensForVoiceOver: ViewModifier {
        let isOn: Bool
        let open: () -> Void
        func body(content: Content) -> some View { if isOn { content.accessibilityAction { open() } } else { content } }
    }

    private func open() {
        guard let category = sentence.category else { return }
        PanelController.shared.swap(to: .category(category), from: .overview)
    }

    var text: AttributedString {
        sentence.pieces.reduce(into: AttributedString()) { text, piece in
            var part = AttributedString(piece.text)
            let style = piece.isLead ? Cutaway.Typography.overviewLead : Cutaway.Typography.overviewSentence
            part.font = style.font
            part.tracking = style.tracking
            if piece.isLink {
                part.link = URL(string: "istats-panel:")
                part.underlineStyle = .single
            }
            text += part
        }
    }
}

/// The card with its headings (`matrix` in `part0.js`).
private struct OverviewCard<Content: View>: View {
    let moment: PictureStage.Moment
    @ViewBuilder let content: Content

    var body: some View {
        let colors = Cutaway.colors(for: .overview)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Cutaway.OverviewTable.gap) {
                Text("Who is using what").cutaway(Cutaway.Typography.cardTitle).foregroundStyle(colors.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                if moment != .first {
                    ForEach(OverviewApps.columns, id: \.self) { column in
                        Text(column.overviewTitle).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
                            .fixedSize().frame(width: Cutaway.OverviewTable.column)
                            .accessibilityHidden(true)
                    }
                }
            }
            .lineLimit(1)
            .frame(height: 22)
            .padding(.bottom, 4)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardGround(destination: .overview, radius: Cutaway.Radius.card))
    }
}

private struct OverviewWaitingRows: View {
    var body: some View {
        let track = Cutaway.colors(for: .overview).track
        VStack(spacing: 0) {
            ForEach([92, 118, 74, 104, 93] as [CGFloat], id: \.self) { width in
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 5, style: .circular).fill(track).frame(width: 20, height: 20)
                    Capsule().fill(track).frame(width: width, height: 12)
                    Spacer(minLength: 0)
                    Capsule().fill(track).frame(width: 38, height: 12)
                }
                .frame(height: Cutaway.OverviewTable.row)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct OverviewTable: View {
    @ObservedObject var feed: OverviewAppsFeed
    let moment: PictureStage.Moment
    @Environment(\.openedApp) private var openedApp

    var body: some View {
        OverviewCard(moment: moment) {
            if let rows = feed.rows {
                ForEach(rows) { OverviewAppRow(row: $0, isSelected: $0.id == openedApp).equatable() }
                if rows.isEmpty { message("No app uses anything worth listing.") }
            } else if moment == .paused {
                message("Paused before the apps were read.")
            } else {
                OverviewWaitingRows()
            }
        }
        // Old readings lose most of their colour (`pauseInit` in `part5.js`).
        .saturation(moment == .paused ? CutawayPalette.pausedCardSaturation : 1)
        .contentShape(Rectangle())
        // Nothing may move under the pointer.
        .onHover { feed.hold($0) }
    }

    private func message(_ text: String) -> some View {
        Text(text).cutaway(Cutaway.Typography.body).foregroundStyle(Cutaway.colors(for: .overview).text).padding(.vertical, 6)
    }
}

private struct OverviewAppRow: View, Equatable {
    let row: OverviewAppsFeed.Row
    let isSelected: Bool

    @Environment(\.openApp) private var openApp
    @Environment(\.colorScheme) private var colorScheme
    @State private var isPointedAt = false

    nonisolated static func == (a: Self, b: Self) -> Bool { a.row == b.row && a.isSelected == b.isSelected }

    var body: some View {
        let colors = Cutaway.colors(for: .overview), isDark = colorScheme == .dark
        Button { openApp(row.id) } label: {
            HStack(spacing: Cutaway.OverviewTable.gap) {
                HStack(spacing: 8) {
                    AppIcon(path: row.path, isSystem: row.isSystem, side: 20)
                    Text(row.name).cutaway(Cutaway.Typography.bodyMedium).truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(zip(OverviewApps.columns, row.cells).enumerated()), id: \.offset) { _, cell in
                    let use = CutawayPalette.AppUse(cell.0.overviewCategory, share: cell.1.text.isEmpty ? nil : cell.1.share ?? 0, dark: isDark)
                    Text(cell.1.text)
                        .cutaway(use.isLarge ? Cutaway.Typography.overviewCellStrong : Cutaway.Typography.smallest)
                        .minimumScaleFactor(0.85)
                        .frame(width: Cutaway.OverviewTable.column, height: 24)
                        .background(RoundedRectangle(cornerRadius: 9, style: .circular).fill(Color(use.fill)))
                }
            }
            .foregroundStyle(colors.text)
            .lineLimit(1)
            .steppedBack(row.isGone, to: 0.5)
            .padding(.horizontal, 6)
            .frame(height: Cutaway.OverviewTable.row)
            .background(RoundedRectangle(cornerRadius: 9, style: .circular).fill(isPointedAt || isSelected ? colors.track : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -6)
        .onHover { isPointedAt = $0 }
        .help(row.name)
        .accessibilityLabel(spoken)
        .accessibilityHint("Shows details")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var spoken: String {
        guard !row.isGone else { return "\(row.name), quit or using next to nothing" }
        return "\(row.name): " + zip(OverviewApps.columns, row.cells).map { column, cell in
            let value = cell.text.isEmpty ? "none" : cell.text == "—" ? "no reading" : cell.text + (column == .disk ? " a second" : "")
            return "\(column.overviewTitle) \(value)"
        }.joined(separator: ", ")
    }
}

extension AppReading {
    var overviewTitle: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .graphics: return "GPU"
        case .disk: return "Disk"
        case .processorPower: return "Power"
        }
    }

    /// Whose colour the column has.
    var overviewCategory: MetricCategory {
        switch self {
        case .cpu: return .cpu
        case .memory: return .memory
        case .graphics: return .gpu
        case .disk: return .disk
        case .processorPower: return .power
        }
    }
}
