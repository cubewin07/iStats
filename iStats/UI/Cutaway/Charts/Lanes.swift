import SwiftUI
import iStatsCore

/// Heat and the apps that were busy, minute by minute on one time axis. A thin line marks where the heat began to rise.
struct Lanes: View {
    struct Lane: Identifiable, Hashable {
        let id: String
        let name: String
        /// One per minute. Nil where nothing was read, 0 if the app was not running.
        let values: [Double?]

        init(id: String, name: String, values: [Double?]) {
            self.id = id
            self.name = name
            self.values = values
        }

        init(_ lane: HeatTimeline.Lane) { self.init(id: lane.id, name: lane.name, values: lane.values) }
    }

    /// A stretch in which an app was about equally busy.
    struct Span: Hashable {
        let minutes: ClosedRange<Int>
        /// 0.3, 0.6 or 1.
        let strength: Double
    }

    static let width: CGFloat = 186
    private static let labels: CGFloat = 122
    private static let heatSize = CGSize(width: width, height: 44)

    let destination: PanelDestination
    /// "CPU" for "CPU heat".
    let part: String
    /// The start of each minute, oldest first.
    let minutes: [Date]
    let celsius: [Double?]
    let lanes: [Lane]
    /// Index of the minute in which the heat began to rise.
    var riseMinute: Int?
    var icons: [String: CGImage] = [:]
    let formatHeat: (Double) -> String
    let formatActivity: (Double) -> String
    var select: ((String) -> Void)?
    @State private var ownScrub = ChartScrub()
    var scrub: ChartScrub?
    @Environment(\.isChartPaused) private var isPaused

    struct Shown: Hashable {
        let destination: PanelDestination
        let points: [ChartPoint]
        let plot: ChartPlot
        let isPaused: Bool
    }

    /// One minute may be missing between two that belong together.
    static let longestGap: TimeInterval = 150

    var body: some View {
        let shown = shown, colors = Cutaway.colors(for: destination), scrub = scrub ?? ownScrub
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("\(part) heat").cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(colors.text)
                    .lineLimit(1).frame(width: Self.labels, alignment: .leading)
                ChartImage(reading: shown, size: Self.heatSize, draw: Self.draw)
                    .overlay {
                        if !shown.points.isEmpty {
                            let curve = SmoothCurve(points: shown.points, longestGap: Self.longestGap)
                            ChartPointer(
                                chart: "lanes", destination: destination, size: Self.heatSize, plot: shown.plot, points: shown.points,
                                longestGap: Self.longestGap, summary: summary, spoken: spoken,
                                dots: { moment in curve.height(at: moment).map { [.init(y: shown.plot.y($0), ink: .accent)] } ?? [] }, scrub: scrub)
                        }
                    }
                    .frame(width: Self.width, height: Self.heatSize.height)
                Spacer(minLength: 0)
                LaneValue(destination: destination, minutes: minutes, values: celsius, format: formatHeat, scrub: scrub)
            }
            .frame(height: 50)
            .accessibilityElement(children: .contain)
            let busiest = lanes.flatMap(\.values).compactMap { $0 }.max() ?? 0
            ForEach(lanes) { lane in
                ChartRow(id: lane.id, select: select) {
                    HStack(spacing: 0) {
                        HStack(spacing: 8) {
                            ChartIcon(image: icons[lane.id], size: 20, destination: destination)
                            Text(lane.name).cutaway(Cutaway.Typography.body).foregroundStyle(colors.text).lineLimit(1)
                        }
                        .frame(width: Self.labels - 6, alignment: .leading).padding(.trailing, 6)
                        LaneTrack(destination: destination, count: minutes.count, spans: Self.spans(lane.values, busiest: busiest), isPaused: isPaused)
                        Spacer(minLength: 0)
                        LaneValue(destination: destination, minutes: minutes, values: lane.values, format: formatActivity, scrub: scrub)
                    }
                    .frame(height: 30)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(lane.name), \(lane.values.last.flatMap { $0 }.map(formatActivity) ?? "not known") now")
                .accessibilityAddTraits(select == nil ? [] : .isButton)
                .accessibilityAction { select?(lane.id) }
            }
            ChartCaption(destination: destination, start: "\(minutes.count) min ago", plot: shown.plot, now: "now", scrub: scrub)
                .frame(width: Self.width)
                .padding(EdgeInsets(top: 4, leading: Self.labels, bottom: 0, trailing: 0))
        }
        .background(alignment: .topLeading) {
            if let riseMinute, minutes.indices.contains(riseMinute) {
                Rectangle().fill(colors.text.opacity(0.2)).frame(width: 1)
                    .padding(EdgeInsets(top: 4, leading: 0, bottom: 20, trailing: 0))
                    .offset(x: (Self.labels + shown.plot.x(minutes[riseMinute].timeIntervalSince1970)).rounded())
                    .accessibilityHidden(true)
            }
        }
    }

    var shown: Shown {
        let points = zip(minutes, celsius).compactMap { minute, value in value.map { ChartPoint(timestamp: minute.timeIntervalSince1970, value: $0) } }
        let values = points.map(\.value), low = values.min() ?? 0, high = values.max() ?? 0
        // The coolest minute stays above the bottom, and small changes stay small.
        let range = max(18, (high - low + 5) * 18 / 16)
        return Shown(
            destination: destination, points: points,
            plot: ChartPlot(
                start: minutes.first?.timeIntervalSince1970 ?? 0, end: minutes.last?.timeIntervalSince1970 ?? 0, maximum: low - 5 + range,
                minimum: low - 5, rect: CGRect(x: 0, y: 2, width: Self.width, height: 42)),
            isPaused: isPaused)
    }

    /// Joins minutes of about equal use. An app that did next to nothing leaves its track empty.
    static func spans(_ values: [Double?], busiest: Double) -> [Span] {
        guard busiest > 0 else { return [] }
        var spans: [Span] = []
        for (minute, value) in values.enumerated() {
            guard let value, value / busiest >= 0.05 else { continue }
            let share = value / busiest, strength = share > 0.6 ? 1 : share > 0.25 ? 0.6 : 0.3
            if let last = spans.last, last.minutes.upperBound == minute - 1, last.strength == strength {
                spans[spans.count - 1] = Span(minutes: last.minutes.lowerBound...minute, strength: strength)
            } else {
                spans.append(Span(minutes: minute...minute, strength: strength))
            }
        }
        return spans
    }

    private var summary: String {
        let base = ChartText.summary("\(part) heat", "\(minutes.count) minutes", celsius.compactMap { $0 }, format: formatHeat)
        guard let riseMinute else { return base }
        return base + ", began to rise \(minutes.count - 1 - riseMinute) minutes ago"
    }

    private func spoken(_ moment: TimeInterval?) -> String {
        ChartText.reading(at: moment, in: shown.points, longestGap: Self.longestGap, end: shown.plot.end, format: formatHeat)
    }

    static func draw(_ shown: Shown, _ painter: Painter) {
        let color = ChartInk.accent.color(for: shown.destination, dark: painter.isDark, isPaused: shown.isPaused)
        painter.chart(SmoothCurve(points: shown.points, longestGap: longestGap), shown.plot, color: color, width: 2, fill: 0.34)
        if let last = shown.points.last, last.timestamp == shown.plot.end {
            painter.dot(
                at: CGPoint(x: shown.plot.x(last.timestamp), y: shown.plot.y(last.value)), radius: 3.5, color: color,
                edge: ChartInk.card.color(for: shown.destination, dark: painter.isDark))
        }
    }
}

private struct LaneTrack: View {
    let destination: PanelDestination
    let count: Int
    let spans: [Lanes.Span]
    let isPaused: Bool

    var body: some View {
        let color = ChartInk.accent.color(for: destination, isPaused: isPaused)
        // A minute reaches half way to its neighbours, so that the bars begin where the curve above does.
        let step = Lanes.width / CGFloat(max(1, count - 1))
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3).fill(Cutaway.colors(for: destination).track)
            ForEach(spans, id: \.self) { span in
                let start = max(0, (CGFloat(span.minutes.lowerBound) - 0.5) * step)
                let end = min(Lanes.width, (CGFloat(span.minutes.upperBound) + 0.5) * step)
                RoundedRectangle(cornerRadius: 3).fill(color).opacity(span.strength).frame(width: end - start).offset(x: start)
            }
        }
        .frame(width: Lanes.width, height: 6)
    }
}

/// The value of a row at the moment on show.
private struct LaneValue: View {
    let destination: PanelDestination
    let minutes: [Date]
    let values: [Double?]
    let format: (Double) -> String
    @ObservedObject var scrub: ChartScrub

    var body: some View {
        let index = scrub.model.moment.map { moment in minutes.lastIndex { $0.timeIntervalSince1970 <= moment } } ?? values.indices.last
        Text(index.flatMap { values.indices.contains($0) ? values[$0] : nil }.map(format) ?? "—")
            .cutaway(Cutaway.Typography.rowValue).foregroundStyle(Cutaway.colors(for: destination).text)
            .lineLimit(1).fixedSize().frame(width: 44, alignment: .trailing)
            .accessibilityHidden(true)
    }
}
