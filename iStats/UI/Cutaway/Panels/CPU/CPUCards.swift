import SwiftUI
import iStatsCore

/// The cards of the CPU panel on its own two tabs, Now and Details. Apps and History are the same in every panel.
struct CPUCards: View {
    static let destination = PanelDestination.category(.cpu)

    let tab: PopoverTab
    let moment: PictureStage.Moment
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        Group {
            if tab == .detail {
                CPUDetails(coordinator: coordinator)
            } else {
                CPUNow(moment: moment, coordinator: coordinator, preferences: preferences)
            }
        }
        .environment(\.isChartPaused, moment == .paused)
    }
}

/// A coloured dot with a name and its share, as below a bar.
struct ShareKey: View {
    let destination: PanelDestination
    let ink: ChartInk
    let name: String
    let value: String

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        HStack(spacing: 6) {
            ChartInkDot(ink: ink, destination: destination)
            HStack(spacing: 5.5) {
                Text(name).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
                Text(value).cutaway(Cutaway.Typography.smallNumberStrong).foregroundStyle(colors.text)
            }
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
    }
}
