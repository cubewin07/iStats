import SwiftUI
import iStatsCore

/// Now on a Mac without a battery (`part5.js`).
struct PowerNow: View {
    let reading: BatteryPanelReading
    let isPaused: Bool
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    static let title = "Apps that use the most"

    var body: some View {
        PanelCard(destination: BatteryCards.destination, title: Self.title, term: .appEnergy, note: "Processor power now") {
            if let total = reading.appWatts {
                let others = max(0, total - reading.apps.reduce(0) { $0 + $1.watts })
                ScaleBar(
                    destination: BatteryCards.destination,
                    parts: reading.apps.enumerated().map { .init(name: $1.name, value: $1.watts, ink: .tone($0)) }
                        + [.init(name: "Everything else", value: others, ink: .everythingElse)],
                    format: Self.watts)
                    .padding(.bottom, 3)
                VStack(spacing: 0) {
                    ForEach(Array(reading.apps.enumerated()), id: \.element.id) { PowerAppRow(app: $1, ink: .tone($0)) }
                }
            } else {
                CardText(text: isPaused ? "Paused before the apps were read." : "Reading the apps…")
            }
        }
        let day = reading.power?.day
        if day != nil || reading.blockers != nil {
            PlainCard {
                if let day {
                    let clock = PanelClock(locale: locale, timeZone: timeZone)
                    BatteryRow(
                        name: "Lowest and highest \(day.words(clock: clock.time))",
                        value: "\(Int(day.range.lowerBound.rounded())) W and \(Int(day.range.upperBound.rounded())) W")
                }
                if let blockers = reading.blockers { AwakeRow(blockers: blockers) }
            }
        }
    }

    static func watts(_ watts: Double) -> String { AppText.value(watts, of: .processorPower) }
}

private struct PowerAppRow: View {
    let app: BatteryPanelReading.App
    let ink: ChartInk

    @Environment(\.openApp) private var openApp
    @Environment(\.isChartPaused) private var isPaused
    @State private var isPointedAt = false

    var body: some View {
        let colors = Cutaway.colors(for: BatteryCards.destination)
        Button { openApp(app.id) } label: {
            HStack(spacing: 9) {
                ChartInkDot(ink: ink, destination: BatteryCards.destination)
                AppIcon(path: app.path, isSystem: app.isSystem, side: 20).saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(app.name).cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(colors.text).truncationMode(.tail)
                    if let minutes = app.busyMinutes {
                        Text("busy for \(minutes) min").cutaway(Cutaway.Typography.smallNumber).foregroundStyle(colors.secondTextOnCard).layoutPriority(1)
                    }
                }
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(PowerNow.watts(app.watts)).cutaway(Cutaway.Typography.rowValue).foregroundStyle(colors.text).lineLimit(1).fixedSize()
            }
            .frame(height: 30)
            .background { RoundedRectangle(cornerRadius: 9, style: .circular).fill(isPointedAt ? colors.track : .clear).padding(.horizontal, -6) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isPointedAt = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Shows details")
    }
}
