import SwiftUI
import iStatsCore

/// The three largest apps and everything else over the last minute, on top of each other. The upper edge is the total.
struct StackedMinute: View {
    struct Layer: Hashable {
        let name: String
        let ink: ChartInk
    }

    static let size = CGSize(width: 368, height: 86)

    let destination: PanelDestination
    var size = StackedMinute.size
    /// The lowest first; everything else is the last.
    let layers: [Layer]
    /// Oldest first, with one value for each layer.
    let moments: [StackedCurve.Moment]
    let longestGap: TimeInterval
    /// The value at the top.
    let maximum: Double
    /// Left out, the time of the last reading.
    var end: TimeInterval?
    var seconds: TimeInterval = 60
    var span = "minute"
    /// Such as "CPU use of the apps".
    let name: String
    let format: (Double) -> String
    @State private var ownScrub = ChartScrub()
    var scrub: ChartScrub?
    @Environment(\.isChartPaused) private var isPaused

    struct Shown: Hashable {
        let destination: PanelDestination
        let inks: [ChartInk]
        let moments: [StackedCurve.Moment]
        let plot: ChartPlot
        let longestGap: TimeInterval
        let isPaused: Bool
    }

    var body: some View {
        let shown = shown, scrub = scrub ?? ownScrub
        VStack(spacing: 0) {
            ChartImage(reading: shown, size: size, draw: Self.draw)
                .overlay {
                    if !shown.moments.isEmpty {
                        ChartPointer(
                            chart: name, destination: destination, size: size, plot: shown.plot, points: totals, longestGap: longestGap,
                            summary: ChartText.summary(name, span, shown.moments.filter { shown.plot.contains($0.timestamp) }.map(\.total).filter(\.isFinite), format: format),
                            spoken: spoken, dots: dots, scrub: scrub)
                    }
                }
                .frame(width: size.width, height: size.height)
            ChartCaption(
                destination: destination, start: seconds == 60 ? "1 minute ago" : ChartText.ago(seconds), plot: shown.plot, isStrong: true, scrub: scrub)
                .padding(EdgeInsets(top: 5, leading: 0, bottom: 4, trailing: 0))
        }
        .frame(width: size.width)
    }

    var totals: [ChartPoint] { moments.map { ChartPoint(timestamp: $0.timestamp, value: $0.total) } }

    var shown: Shown {
        let end = end ?? moments.last?.timestamp ?? 0
        return Shown(
            destination: destination, inks: layers.map(\.ink),
            moments: moments.filter { $0.timestamp > end - seconds - longestGap && $0.timestamp <= end },
            plot: ChartPlot(start: end - seconds, end: end, maximum: maximum, rect: CGRect(origin: .zero, size: size)),
            longestGap: longestGap, isPaused: isPaused)
    }

    /// The stored reading at a moment, for the rows below the chart. Nil where nothing was recorded.
    static func reading(at model: ScrubModel, in moments: [StackedCurve.Moment], longestGap: TimeInterval) -> StackedCurve.Moment? {
        let points = moments.map { ChartPoint(timestamp: $0.timestamp, value: 0) }
        guard let found = model.reading(in: points, longestGap: longestGap) else { return nil }
        return moments.last { $0.timestamp == found.timestamp }
    }

    /// On the total and on the edge of the largest app.
    private func dots(_ moment: TimeInterval) -> [ChartPointer.Dot] {
        guard let read = Self.at(moment, in: moments, longestGap: longestGap), let first = read.values.first, let ink = layers.first?.ink else { return [] }
        return [.init(y: shown.plot.y(read.total), ink: .text), .init(y: shown.plot.y(first), ink: ink)]
    }

    private static func at(_ moment: TimeInterval?, in moments: [StackedCurve.Moment], longestGap: TimeInterval) -> StackedCurve.Moment? {
        guard let moment else { return moments.last }
        return moments.min { abs($0.timestamp - moment) < abs($1.timestamp - moment) }
            .flatMap { abs($0.timestamp - moment) <= longestGap / 2 ? $0 : nil }
    }

    private func spoken(_ moment: TimeInterval?) -> String {
        let when = moment.map { ChartText.ago(shown.plot.end - $0) } ?? "now"
        guard let read = Self.at(moment, in: moments, longestGap: longestGap) else { return "\(when), nothing recorded" }
        return ([when + ", \(format(read.total)) in all"] + zip(layers, read.values).map { "\($0.name) \(format($1))" }).joined(separator: ", ")
    }

    static func draw(_ shown: Shown, _ painter: Painter) {
        let plot = shown.plot, curve = StackedCurve(moments: shown.moments, longestGap: shown.longestGap)
        func place(_ point: LiveChartMath.Point2D) -> CGPoint { CGPoint(x: plot.x(point.x), y: plot.y(point.y)) }
        /// Between the edge of a layer and the one below it.
        func band(_ run: StackedCurve.Run, _ layer: Int) -> CGPath {
            let path = CGMutablePath()
            guard let first = run.edges[layer].first, let last = run.edges[layer].last else {
                // One moment alone is a narrow bar.
                let moment = run.moments[0], lower = moment.values.prefix(layer).reduce(0, +)
                let top = plot.y(lower + moment.values[layer]), right = min(plot.rect.maxX, plot.x(moment.timestamp) + 1.5)
                path.addRect(CGRect(x: right - 3, y: top, width: 3, height: plot.y(lower) - top))
                return path
            }
            path.move(to: place(first.start))
            for segment in run.edges[layer] { path.addCurve(to: place(segment.end), control1: place(segment.control1), control2: place(segment.control2)) }
            if layer == 0 {
                path.addLine(to: CGPoint(x: plot.x(last.end.x), y: plot.base))
                path.addLine(to: CGPoint(x: plot.x(first.start.x), y: plot.base))
            } else {
                let below = run.edges[layer - 1]
                path.addLine(to: place(below[below.count - 1].end))
                for segment in below.reversed() { path.addCurve(to: place(segment.start), control1: place(segment.control2), control2: place(segment.control1)) }
            }
            path.closeSubpath()
            return path
        }
        painter.within(Painter.rounded(plot.rect, topLeft: 0, topRight: 0, bottomRight: 8, bottomLeft: 8)) {
            for layer in shown.inks.indices.reversed() {
                let path = CGMutablePath()
                for run in curve.runs where layer < run.edges.count { path.addPath(band(run, layer)) }
                let color = shown.inks[layer].color(for: shown.destination, dark: painter.isDark, isPaused: shown.isPaused)
                let isQuiet = shown.inks[layer] == .everythingElse
                painter.fillDown(path, [
                    // A little stronger at the foot than on the board in the dark: real readings are often low and wide.
                    (0, color.withAlpha(isQuiet ? 0.7 : 1)), (1, color.withAlpha(isQuiet ? (painter.isDark ? 0.5 : 0.3) : painter.isDark ? 0.72 : 0.86)),
                ])
            }
        }
    }
}
