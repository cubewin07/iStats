import SwiftUI
import iStatsCore

/// The small chart of one reading over the last minute: a line, with or without a soft area below it.
///
///     MinuteArea(
///         destination: .category(.cpu), size: CGSize(width: 224, height: 20), points: points, longestGap: 6, style: .appLine,
///         name: "Xcode", format: { "\(Int($0))%" })
///
/// With `scrub` it can be pointed at and read with the arrow keys. In a row that already says its value, leave out
/// `name`, and VoiceOver passes over it.
struct MinuteArea: View {
    struct Style: Hashable {
        var lineWidth: CGFloat
        /// Strength of the area at its highest point; nil for a line alone.
        var fill: Double?
        /// Begins clear and is full after a quarter of the width.
        var fadesIn = false
        /// Below the lowest value.
        var bottomSpace: CGFloat = 1

        /// In the rows of the GPU panel, 150 x 34.
        static let strip = Style(lineWidth: 1.75, fill: 0.38, fadesIn: true)
        /// In the app card, 224 x 20.
        static let appLine = Style(lineWidth: 1.75)
        /// One core, 150 x 28, and one fan, 200 x 30.
        static let line = Style(lineWidth: 1.8)
        /// All cores in Details, 82 x 20.
        static let coreLine = Style(lineWidth: 1.5)
        /// The response time, 368 x 44.
        static let wide = Style(lineWidth: 2, fill: 0.26, bottomSpace: 2)
    }

    let destination: PanelDestination
    let size: CGSize
    /// Oldest first. One reading from just before the minute lets the line begin at the edge.
    let points: [ChartPoint]
    /// `SmoothCurve.longestGap(interval:)`. Longer without a reading is a gap in the line.
    let longestGap: TimeInterval
    var style = Style.strip
    var ink = ChartInk.accent
    /// The value at the top. Left out, a little above the highest reading.
    var maximum: Double?
    /// The time at the right edge. Left out, that of the last reading.
    var end: TimeInterval?
    var seconds: TimeInterval = 60
    /// "minute" in "over the last minute".
    var span = "minute"
    /// Readings to mark with a dot, such as slow answers.
    var marks: [TimeInterval] = []
    var name: String?
    var format: (Double) -> String = { "\(Int($0.rounded()))" }
    var scrub: ChartScrub?
    @Environment(\.isChartPaused) private var isPaused

    struct Shown: Hashable {
        let destination: PanelDestination
        let points: [ChartPoint]
        let plot: ChartPlot
        let longestGap: TimeInterval
        let style: Style
        let ink: ChartInk
        let marks: [TimeInterval]
        let isPaused: Bool
    }

    var body: some View {
        let shown = shown
        ChartImage(reading: shown, size: size, draw: Self.draw)
            .overlay {
                if let scrub, !points.isEmpty {
                    let curve = SmoothCurve(points: points, longestGap: longestGap)
                    ChartPointer(
                        chart: name ?? "minute", destination: destination, size: size, plot: shown.plot, points: points, longestGap: longestGap,
                        summary: summary, spoken: spoken,
                        dots: { moment in curve.height(at: moment).map { [.init(y: shown.plot.y($0), ink: ink)] } ?? [] }, scrub: scrub)
                } else if name != nil {
                    Color.clear.accessibilityElement().accessibilityLabel(summary).accessibilityValue(spoken(nil))
                }
            }
            .frame(width: size.width, height: size.height)
    }

    var shown: Shown {
        let end = end ?? points.last?.timestamp ?? 0
        let inside = points.filter { $0.timestamp > end - seconds - longestGap && $0.timestamp <= end }
        let highest = inside.map(\.value).filter(\.isFinite).max() ?? 0
        // Room for the line at the top.
        let rect = CGRect(x: 0, y: 1, width: size.width, height: size.height - 1 - style.bottomSpace)
        return Shown(
            destination: destination, points: inside,
            plot: ChartPlot(start: end - seconds, end: end, maximum: maximum ?? max(highest * 1.15, .leastNonzeroMagnitude), rect: rect),
            longestGap: longestGap, style: style, ink: ink, marks: marks, isPaused: isPaused)
    }

    static func draw(_ shown: Shown, _ painter: Painter) {
        let color = shown.ink.color(for: shown.destination, dark: painter.isDark, isPaused: shown.isPaused)
        let curve = SmoothCurve(points: shown.points, longestGap: shown.longestGap)
        let plot = shown.plot
        painter.chart(curve, plot, color: color, width: shown.style.lineWidth, fill: shown.style.fill)
        if shown.style.fadesIn { painter.fadeIn(from: plot.rect.minX, to: plot.rect.minX + plot.rect.width * 0.24) }
        for moment in shown.marks where plot.contains(moment) {
            guard let value = curve.height(at: moment) else { continue }
            painter.dot(
                at: CGPoint(x: plot.x(moment), y: plot.y(value)), radius: 4,
                color: ChartInk.slowAnswer.color(for: shown.destination, dark: painter.isDark, isPaused: shown.isPaused),
                edge: ChartInk.card.color(for: shown.destination, dark: painter.isDark))
        }
    }

    private var summary: String {
        let values = shown.points.filter { shown.plot.contains($0.timestamp) }.map(\.value).filter(\.isFinite)
        return ChartText.summary(name ?? "Reading", span, values, format: format)
    }

    private func spoken(_ moment: TimeInterval?) -> String {
        var model = ScrubModel()
        if let moment { model.point(at: moment, on: "", points: points, longestGap: longestGap) }
        let value = model.reading(in: points, longestGap: longestGap).map { format($0.value) } ?? "nothing recorded"
        return moment.map { "\(ChartText.ago(shown.plot.end - $0)), \(value)" } ?? "now \(value)"
    }
}
