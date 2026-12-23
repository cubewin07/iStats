import SwiftUI
import iStatsCore

/// One line on a `TrendCard`.
public struct TrendSeries: Identifiable {
    public let label: String
    public let points: [TrendPoint]
    public let color: Color
    public var id: String { label }

    public init(_ label: String, points: [TrendPoint], color: Color) {
        self.label = label
        self.points = points
        self.color = color
    }
}

extension Array {
    /// Chart points for a sample history. Samples where the metric was not reported are skipped
    /// rather than drawn as zero.
    func trend<Value: Sendable>(_ metric: (Value) -> Double?) -> [TrendPoint] where Element == Sample<Value> {
        compactMap { sample in
            metric(sample.value).map { TrendPoint(date: sample.timestamp, value: $0) }
        }
    }
}

/// A history chart that can be read precisely: hover to see the value and age of any sample.
///
/// Peak values are always visible, so hovering adds detail but never hides anything.
/// All series share one scale and must come from the same history.
public struct TrendCard: View {
    public let title: String
    public let series: [TrendSeries]
    public let range: ClosedRange<Double>
    public let interval: TimeInterval
    public let height: CGFloat
    private let format: (Double) -> String

    public static let capacity = 60

    @State private var hoverX: CGFloat?
    @State private var plotWidth: CGFloat = 0

    public init(
        _ title: String,
        series: [TrendSeries],
        range: ClosedRange<Double>,
        interval: TimeInterval,
        height: CGFloat = 56,
        format: @escaping (Double) -> String
    ) {
        self.title = title
        self.series = series
        self.range = range
        self.interval = interval
        self.height = height
        self.format = format
    }

    /// A zero-based scale with headroom above the highest value and a floor, so a quiet signal
    /// is not magnified into noise.
    public static func autoRange(_ series: [TrendSeries], floor: Double) -> ClosedRange<Double> {
        let peak = series.flatMap(\.points).map(\.value).max() ?? 0
        return 0...max(floor, peak * 1.1)
    }

    private var hoverIndex: Int? {
        guard let x = hoverX, let count = series.first?.points.count, count >= 2 else { return nil }
        return TrendMath.sampleIndex(
            atX: Double(x - RollingGraphView.inset),
            width: Double(plotWidth - RollingGraphView.inset * 2),
            count: count,
            capacity: Self.capacity
        )
    }

    private var windowText: String {
        let window = TrendMath.windowDuration(
            points: series.first?.points ?? [],
            capacity: Self.capacity,
            interval: interval
        )
        // Sixty samples span 59 intervals; "2 min" reads better than "1m 58s".
        return TrendMath.formatDuration(window > 60 ? (window / 10).rounded() * 10 : window)
    }

    private func ageText(at index: Int) -> String {
        guard let points = series.first?.points, let last = points.last, index < points.count else { return "" }
        let age = last.date.timeIntervalSince(points[index].date)
        return age < 0.5 ? "latest" : "\(TrendMath.formatDuration(age)) ago"
    }

    /// The hovered value, or the window peak when nothing is hovered.
    private func readout(_ line: TrendSeries) -> String {
        if let index = hoverIndex, index < line.points.count {
            return format(line.points[index].value)
        }
        return line.points.map(\.value).max().map(format) ?? "—"
    }

    private var hasEnoughData: Bool {
        (series.first?.points.count ?? 0) >= 2
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(PopoverFont.section)
                    .foregroundColor(.primary)
                Spacer(minLength: 4)
                Text(headline)
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            if series.count > 1 {
                HStack(spacing: 12) {
                    ForEach(series) { line in
                        HStack(spacing: 4) {
                            Capsule().fill(line.color).frame(width: 10, height: 3)
                            Text(line.label)
                                .font(PopoverFont.caption)
                                .foregroundColor(.secondary)
                            Text(readout(line))
                                .font(PopoverFont.rowValue)
                                .foregroundColor(.primary)
                        }
                        .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }

            plot

            HStack {
                Text("\(windowText) ago")
                Spacer()
                Text("Latest")
            }
            .font(PopoverFont.caption)
            .foregroundColor(.secondary)
        }
        .popoverCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), last \(windowText)")
        .accessibilityValue(accessibilitySummary)
    }

    private var headline: String {
        guard hasEnoughData else { return "Collecting…" }
        if series.count > 1 {
            return hoverIndex.map(ageText(at:)) ?? "Peak"
        }
        guard let line = series.first else { return "" }
        if let index = hoverIndex {
            return "\(readout(line)) · \(ageText(at: index))"
        }
        return "Peak \(readout(line))"
    }

    private var plot: some View {
        ZStack {
            ForEach(Array(series.enumerated()), id: \.element.id) { offset, line in
                RollingGraphView(
                    values: line.points.map(\.value),
                    minValue: range.lowerBound,
                    maxValue: range.upperBound,
                    tintColor: line.color,
                    capacity: Self.capacity,
                    height: height,
                    showGrid: offset == 0,
                    showsBackground: offset == 0,
                    fillsArea: series.count == 1,
                    highlightedIndex: hoverIndex
                )
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { plotWidth = geo.size.width }
                    .onChange(of: geo.size.width) { plotWidth = $0 }
            }
        )
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let location): hoverX = location.x
            case .ended: hoverX = nil
            }
        }
    }

    private var accessibilitySummary: String {
        guard hasEnoughData else { return "Collecting data" }
        return series.map { line in
            let values = line.points.map(\.value)
            let stats = [
                values.last.map { "latest \(format($0))" },
                values.max().map { "peak \(format($0))" },
                TrendMath.average(line.points).map { "average \(format($0))" }
            ].compactMap { $0 }.joined(separator: ", ")
            return series.count > 1 ? "\(line.label): \(stats)" : stats
        }.joined(separator: ". ")
    }
}
