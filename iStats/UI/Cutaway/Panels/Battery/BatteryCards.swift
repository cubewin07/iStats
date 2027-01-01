import SwiftUI
import iStatsCore

/// The cards of the Battery panel on its own tabs, and of the Power panel. Apps and History are the same in every panel.
struct BatteryCards: View {
    static let destination = PanelDestination.category(.power)
    static let title = "Where the power goes"

    let tab: PopoverTab
    let moment: PictureStage.Moment
    let coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    @StateObject private var model: BatteryPanelModel

    init(tab: PopoverTab, moment: PictureStage.Moment, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.tab = tab
        self.moment = moment
        self.coordinator = coordinator
        self.preferences = preferences
        _model = StateObject(wrappedValue: .shared(for: coordinator))
    }

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if let reading = model.reading {
                switch tab {
                case .charger: BatteryCharger(reading: reading)
                case .health: BatteryHealth(reading: reading, unit: preferences.temperatureUnit)
                default:
                    if reading.sample.hasBattery {
                        BatteryNow(reading: reading, model: model, isPaused: moment == .paused)
                    } else {
                        PowerNow(reading: reading, isPaused: moment == .paused)
                    }
                }
            } else {
                WaitingCard(destination: Self.destination, tab: tab)
            }
        }
        .environment(\.isChartPaused, moment == .paused)
        .onAppear { AppIconCache.shared.startDemand() }
        .onDisappear { AppIconCache.shared.stopDemand() }
    }
}

/// A name on the left and a value on the right (`row` in `part0.js`).
struct BatteryRow: View {
    let name: String
    let value: String
    var term: MetricTerm?
    var help: String?

    var body: some View {
        let colors = Cutaway.colors(for: BatteryCards.destination)
        HStack(spacing: 5) {
            Text(name).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard).fixedSize()
            if let term { ExplainButton(term: term, color: colors.text) }
            Spacer(minLength: 8)
            Text(value).cutaway(Cutaway.Typography.bodyNumber).foregroundStyle(colors.text)
                .multilineTextAlignment(.trailing).lineLimit(2).help(help ?? "")
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .combine)
    }
}

/// A bar whose filled part is a share of the whole width.
struct ShareBar: View {
    let share: Double
    var height: CGFloat = 6
    var ink = ChartInk.accent
    @Environment(\.isChartPaused) private var isPaused

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .circular).fill(Cutaway.colors(for: BatteryCards.destination).track)
                Capsule(style: .circular).fill(ink.color(for: BatteryCards.destination, isPaused: isPaused))
                    .frame(width: share > 0 ? max(height, min(1, share) * proxy.size.width) : 0)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Plain words in a card.
struct CardText: View {
    let text: String
    var isSmall = false

    var body: some View {
        Text(text).cutaway(isSmall ? Cutaway.Typography.small : Cutaway.Typography.body).boardLines(isSmall ? 2 : 3)
            .foregroundStyle(Cutaway.colors(for: BatteryCards.destination).secondTextOnCard)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What keeps the Mac from sleeping, as one row.
struct AwakeRow: View {
    let blockers: [SleepBlocker]

    var body: some View {
        BatteryRow(name: "Keeping it awake", value: Self.names(blockers), term: .keepingAwake, help: Self.reasons(blockers))
    }

    static func names(_ blockers: [SleepBlocker]) -> String {
        var names: [String] = []
        for blocker in blockers where !names.contains(blocker.name) { names.append(blocker.name) }
        guard names.count > 3 else { return names.isEmpty ? "Nothing" : names.joined(separator: ", ") }
        return names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) more"
    }

    static func reasons(_ blockers: [SleepBlocker]) -> String {
        blockers.map { "\($0.name): \($0.kind.label.prefix(1).lowercased() + $0.kind.label.dropFirst())" }.joined(separator: "\n")
    }
}
