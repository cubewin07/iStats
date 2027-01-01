import SwiftUI
import iStatsCore

/// Two bars for each app that begin on one line, such as reading and writing.
struct PairedBars: View {
    struct Row: Identifiable {
        let id: String
        let name: String
        /// Nil in a chart without real apps, which keeps the place of the icon.
        var app: App?
        let first: Double
        let second: Double
    }

    struct App {
        let path: String?
        let isSystem: Bool
    }

    /// "Read" and "Write".
    struct Names { let first: String, second: String }

    let destination: PanelDestination
    let names: Names
    let rows: [Row]
    /// Without the unit, which the heading says.
    let format: (Double) -> String
    /// Whole words for VoiceOver, such as "52 megabytes a second".
    let spoken: (Double) -> String
    var select: ((String) -> Void)?
    @Environment(\.isChartPaused) private var isPaused

    static let longest: CGFloat = 196
    static let rowHeight: CGFloat = 38

    var body: some View {
        let most = rows.flatMap { [$0.first, $0.second] }.filter(\.isFinite).max() ?? 0
        VStack(spacing: 0) {
            ForEach(rows) { row in
                // A row without an identifier is several together, and has no card.
                ChartRow(id: row.id, select: row.id.isEmpty ? nil : select) {
                    HStack(spacing: 9) {
                        if let app = row.app {
                            AppIcon(path: app.path, isSystem: app.isSystem, side: 22).saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1)
                        } else {
                            ChartIcon(image: nil, size: 22, destination: destination)
                        }
                        Text(row.name).cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(Cutaway.colors(for: destination).text)
                            .lineLimit(1).frame(width: 82, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            bar(row.first, most, .tone(0))
                            bar(row.second, most, .tone(1))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: Self.rowHeight)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "\(row.name), \(names.first.lowercased()) \(spoken(row.first)), \(names.second.lowercased()) \(spoken(row.second))")
                .accessibilityAddTraits(select == nil || row.id.isEmpty ? [] : .isButton)
                .accessibilityAction { if !row.id.isEmpty { select?(row.id) } }
            }
        }
    }

    static func width(_ value: Double, of most: Double) -> CGFloat {
        guard most > 0, value.isFinite else { return 5 }
        return max(5, CGFloat(value / most) * longest)
    }

    private func bar(_ value: Double, _ most: Double, _ ink: ChartInk) -> some View {
        HStack(spacing: 7) {
            Capsule().fill(ink.color(for: destination, isPaused: isPaused)).frame(width: Self.width(value, of: most), height: 5)
            Text(format(value)).cutaway(Cutaway.Typography.smallNumberMedium).foregroundStyle(Cutaway.colors(for: destination).text)
                .lineLimit(1).fixedSize()
        }
        .frame(height: 13)
    }

    /// Belongs at the right of the card's heading.
    struct Legend: View {
        let destination: PanelDestination
        let names: Names
        @Environment(\.isChartPaused) private var isPaused

        var body: some View {
            HStack(spacing: 14) {
                item(names.first, .tone(0))
                item(names.second, .tone(1))
            }
            .accessibilityHidden(true)
        }

        private func item(_ name: String, _ ink: ChartInk) -> some View {
            HStack(spacing: 6) {
                Circle().fill(ink.color(for: destination, isPaused: isPaused)).frame(width: 8, height: 8)
                Text(name).cutaway(Cutaway.Typography.small).foregroundStyle(Cutaway.colors(for: destination).secondTextOnCard)
            }
        }
    }
}

/// A row of a chart that may open its app.
struct ChartRow<Content: View>: View {
    let id: String
    let select: ((String) -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        if let select {
            Button { select(id) } label: { content.contentShape(Rectangle()) }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

/// The icon of an app, or an empty place in its shape until there is one.
struct ChartIcon: View {
    let image: CGImage?
    let size: CGFloat
    let destination: PanelDestination

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.24).fill(Cutaway.colors(for: destination).track)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
