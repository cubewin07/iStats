import SwiftUI
import iStatsCore

/// Memory pressure over an hour. The line is the colour of its panel, and amber where memory was tight.
struct PressureLine: View {
    static let size = CGSize(width: 368, height: 40)

    let destination: PanelDestination
    var size = PressureLine.size
    /// Oldest first.
    let points: [ChartPoint]
    /// The times when memory was tight, from `stretches(of:longestGap:)`.
    let tight: [ClosedRange<TimeInterval>]
    let longestGap: TimeInterval
    var maximum = 100.0
    var end: TimeInterval?
    var seconds: TimeInterval = 3600
    var span = "hour"
    var name = "Memory pressure"
    var format: (Double) -> String = { "\(Int($0.rounded()))%" }
    /// The sentence below, such as "Normal now. Tight for 4 minutes at 14:05."
    var caption: String?
    @State private var ownScrub = ChartScrub()
    var scrub: ChartScrub?
    @Environment(\.isChartPaused) private var isPaused

    struct Shown: Hashable {
        let destination: PanelDestination
        let points: [ChartPoint]
        let tight: [ClosedRange<TimeInterval>]
        let plot: ChartPlot
        let longestGap: TimeInterval
        let isPaused: Bool
    }

    var body: some View {
        let shown = shown
        VStack(alignment: .leading, spacing: 7) {
            ChartImage(reading: shown, size: size, draw: Self.draw)
                .overlay {
                    if !points.isEmpty {
                        let curve = SmoothCurve(points: points, longestGap: longestGap)
                        ChartPointer(
                            chart: name, destination: destination, size: size, plot: shown.plot, points: points, longestGap: longestGap,
                            summary: summary, spoken: spoken,
                            dots: { moment in
                                curve.height(at: moment).map { [.init(y: shown.plot.y($0), ink: isTight(moment) ? .warning : .accent)] } ?? []
                            }, scrub: scrub ?? ownScrub)
                    }
                }
                .frame(width: size.width, height: size.height)
            if let caption {
                Text(caption).cutaway(Cutaway.Typography.small).foregroundStyle(Cutaway.colors(for: destination).secondTextOnCard)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: size.width, alignment: .leading)
    }

    /// The times when the level was above normal, from the `memoryPressure` series: 0 is normal, 1 is tight, 2 is critical.
    /// Averages of a minute lie between them, and count from a half.
    static func stretches(of levels: [ChartPoint], longestGap: TimeInterval) -> [ClosedRange<TimeInterval>] {
        var found: [ClosedRange<TimeInterval>] = [], last: TimeInterval?
        for level in levels where level.value.isFinite {
            guard level.value >= 0.5 else { last = nil; continue }
            if let open = found.last, let end = last, level.timestamp - end <= longestGap {
                found[found.count - 1] = open.lowerBound...max(end, level.timestamp)
            } else {
                found.append(level.timestamp...level.timestamp)
            }
            last = level.timestamp
        }
        return found
    }

    var shown: Shown {
        let end = end ?? points.last?.timestamp ?? 0, start = end - seconds
        return Shown(
            destination: destination, points: points.filter { $0.timestamp > start - longestGap && $0.timestamp <= end },
            tight: tight.filter { $0.upperBound >= start && $0.lowerBound <= end },
            plot: ChartPlot(start: start, end: end, maximum: maximum, rect: CGRect(x: 0, y: 1, width: size.width, height: size.height - 2)),
            longestGap: longestGap, isPaused: isPaused)
    }

    private func isTight(_ moment: TimeInterval) -> Bool { tight.contains { $0.contains(moment) } }

    private var summary: String {
        let base = ChartText.summary(name, span, shown.points.filter { shown.plot.contains($0.timestamp) }.map(\.value), format: format)
        return shown.tight.isEmpty ? base : base + ", tight \(shown.tight.count == 1 ? "once" : "\(shown.tight.count) times")"
    }

    private func spoken(_ moment: TimeInterval?) -> String {
        ChartText.reading(at: moment, in: points, longestGap: longestGap, end: shown.plot.end, format: format)
            + (moment.map(isTight) == true ? ", tight" : "")
    }

    static func draw(_ shown: Shown, _ painter: Painter) {
        func color(_ ink: ChartInk) -> iStatsCore.RGBColor { ink.color(for: shown.destination, dark: painter.isDark, isPaused: shown.isPaused) }
        let accent = color(.accent), warning = color(.warning), plot = shown.plot
        painter.chart(
            SmoothCurve(points: shown.points, longestGap: shown.longestGap), plot, color: accent, width: 2, fill: 0.24,
            stroke: { line in
                guard !shown.tight.isEmpty else { return painter.stroke(line, accent, width: 2, cap: .round) }
                painter.fill(
                    line.copy(strokingWithWidth: 2, lineCap: .round, lineJoin: .round, miterLimit: 10),
                    stops(shown.tight, plot, accent, warning), from: CGPoint(x: plot.rect.minX, y: 0), to: CGPoint(x: plot.rect.maxX, y: 0))
            })
    }

    /// The colour changes over 4.5% of the width, or half the time between two stretches if that is less.
    static func stops(
        _ tight: [ClosedRange<TimeInterval>], _ plot: ChartPlot, _ accent: iStatsCore.RGBColor, _ warning: iStatsCore.RGBColor
    ) -> [Painter.Stop] {
        let shares = tight.map { range in [range.lowerBound, range.upperBound].map { Double((plot.x($0) - plot.rect.minX) / plot.rect.width) } }
        var stops: [Painter.Stop] = []
        for (index, share) in shares.enumerated() {
            let before = index > 0 ? (share[0] - shares[index - 1][1]) / 2 : .infinity
            let after = index + 1 < shares.count ? (shares[index + 1][0] - share[1]) / 2 : .infinity
            stops += [(share[0] - min(0.045, before), accent), (share[0], warning), (share[1], warning), (share[1] + min(0.045, after), accent)]
        }
        // A gradient knows only 0 to 1. A stretch that began before the hour is amber from the edge.
        func color(at share: Double) -> iStatsCore.RGBColor {
            guard let next = stops.firstIndex(where: { $0.position >= share }) else { return accent }
            guard next > 0 else { return accent }
            let (a, b) = (stops[next - 1], stops[next])
            return b.position > a.position ? a.color.mixed(with: b.color, by: (share - a.position) / (b.position - a.position)) : b.color
        }
        return [(0, color(at: 0))] + stops.filter { $0.position > 0 && $0.position < 1 } + [(1, color(at: 1))]
    }
}
