import SwiftUI
import iStatsCore

// What already happened, against the limit (`al` in `nset.js`). The limit lies above the drawing in a view of its own, so
// moving it draws nothing again.

/// The last hour, or today's charge and how it goes on.
struct AlertReplayChart: View {
    struct Shown: Hashable {
        let category: MetricCategory
        var points: [ChartPoint] = []
        /// How it probably goes on: dotted.
        var ahead: [ChartPoint] = []
        var start: TimeInterval = 0
        var end: TimeInterval = 1
        var maximum = 100.0
        var longestGap: TimeInterval = AlertEvaluator.maxReadingGap
        /// How strong the area below the line is.
        var fill = 0.16
        var lineWidth: CGFloat = 1.8
    }

    private struct Sized: Hashable {
        let shown: Shown
        let size: CGSize
    }

    let shown: Shown
    /// Nil where no line stands for the limit.
    let limit: Double?
    /// The chart in words.
    let spoken: String

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Cutaway.color(light: CutawayPalette.alertChart(dark: false), dark: CutawayPalette.alertChart(dark: true))
                if size.width > 0 { ChartImage(reading: Sized(shown: shown, size: size), size: size, draw: Self.draw) }
                if let limit {
                    let y = Self.plot(shown, size).y(limit)
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    .stroke(settingsColors.text, style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                }
            }
        }
        .frame(height: Cutaway.SettingsSize.alertChart)
        .clipShape(RoundedRectangle(cornerRadius: Cutaway.Radius.alertChart, style: .circular))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isImage)
    }

    private static func plot(_ shown: Shown, _ size: CGSize) -> ChartPlot {
        ChartPlot(start: shown.start, end: shown.end, maximum: shown.maximum, rect: CGRect(origin: .zero, size: size))
    }

    private static func draw(_ sized: Sized, _ painter: Painter) {
        let shown = sized.shown, plot = plot(shown, sized.size)
        let accent = ChartInk.accent.color(for: .category(shown.category), dark: painter.isDark)
        // Several readings share a point of the screen. The highest of them stays, or a peak would be counted but not seen.
        let curve = SmoothCurve(
            points: shown.points, longestGap: shown.longestGap, bucketSeconds: (shown.end - shown.start) / Double(max(1, sized.size.width / 3)))
        painter.chart(curve, plot, color: accent, width: shown.lineWidth, fill: shown.fill, bottom: shown.fill)
        guard shown.ahead.count > 1 else { return }
        let path = CGMutablePath()
        path.addLines(between: shown.ahead.map { CGPoint(x: plot.x($0.timestamp), y: plot.y($0.value)) })
        painter.stroke(path, accent, width: 2, dash: [2, 5])
    }
}

/// How full each disk is, against the limit.
struct AlertDiskBars: View {
    struct Bar: Hashable, Sendable {
        let id: String
        let name: String
        let percent: Double
        /// The one the alert is about. The others are fainter.
        let isWatched: Bool
        var text: String { "\(name), \(Int(percent.rounded()))%" }
    }

    let bars: [Bar]
    let limit: Double
    @Environment(\.settingsTint) private var tint

    var body: some View {
        VStack(spacing: 6) {
            ForEach(bars, id: \.id) { bar in
                GeometryReader { proxy in
                    let width = proxy.size.width, filled = width * min(1, max(0, bar.percent / 100))
                    let words = Text(bar.text).cutaway(Cutaway.Typography.smallStrong).lineLimit(1).padding(.horizontal, 10)
                        .frame(width: width, height: Cutaway.SettingsSize.diskBar, alignment: .leading)
                    ZStack(alignment: .leading) {
                        settingsColors.track
                        words.foregroundStyle(settingsColors.text)
                        // White on the filled part, also where the words are longer than it is.
                        ZStack(alignment: .leading) {
                            tint.fill.opacity(bar.isWatched || bars.count == 1 ? 1 : CutawayPalette.otherDisk)
                            words.foregroundStyle(Color(PaletteContrast.white))
                        }
                        .frame(width: width, alignment: .leading)
                        .mask(alignment: .leading) { Rectangle().frame(width: filled) }
                        settingsColors.text.frame(width: 2).offset(x: width * limit / 100)
                    }
                }
                .frame(height: Cutaway.SettingsSize.diskBar)
                .clipShape(RoundedRectangle(cornerRadius: Cutaway.Radius.diskBar, style: .circular))
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bars.map(\.text).joined(separator: ". "))
        .accessibilityAddTraits(.isImage)
    }
}
