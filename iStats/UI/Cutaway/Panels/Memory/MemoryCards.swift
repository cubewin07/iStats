import SwiftUI
import iStatsCore

/// The memory picture in its panel. It follows the memory readings and nothing else.
struct MemoryPanelPicture: View {
    let stage: PictureStage
    @StateObject private var feed: MemoryFeed
    @State private var selected: MemoryCells.Kind?

    init(stage: PictureStage, coordinator: MetricsCoordinator) {
        self.stage = stage
        _feed = StateObject(wrappedValue: MemoryFeed(coordinator: coordinator))
    }

    var body: some View {
        MemoryPicture(reading: feed.reading, stage: stage, selected: $selected)
            .background(WindowSight { feed.setSeen($0) })
    }
}

/// The cards of the Memory panel on its own two tabs, Now and Details. Apps and History are the same in every panel.
struct MemoryCards: View {
    static let destination = PanelDestination.category(.memory)

    let tab: PopoverTab
    let moment: PictureStage.Moment
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        Group {
            if tab == .detail {
                MemoryDetails(coordinator: coordinator, preferences: preferences)
            } else {
                MemoryNow(moment: moment, coordinator: coordinator)
            }
        }
        .environment(\.isChartPaused, moment == .paused)
    }
}

/// One reading with its name on Details (`row` in `part0.js`), with an explanation or a button that copies it.
struct DetailRow: View {
    let destination: PanelDestination
    let name: String
    let value: String
    var term: MetricTerm?
    /// What the button copies. Nil without a button.
    var copies: String?

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        HStack(spacing: 5) {
            HStack(spacing: 5) {
                Text(name).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard).fixedSize()
                if let term { ExplainButton(term: term, color: colors.text) }
            }
            Spacer(minLength: 8)
            Text(value).cutaway(Cutaway.Typography.bodyNumber).foregroundStyle(colors.text).truncationMode(.tail)
                .help(copies ?? "")
                .accessibilityLabel("\(name), \(value)")
            if let copies {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(copies, forType: .string)
                } label: {
                    PartIcon.copy.view(.header).foregroundStyle(colors.secondTextOnCard).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Copy \(name)")
                .accessibilityLabel("Copy \(name)")
            }
        }
        .lineLimit(1)
        .frame(height: 28)
    }
}
