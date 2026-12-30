import SwiftUI
import iStatsCore

/// Shares of one whole, side by side: used and free graphics memory, or who makes the heat.
struct ScaleBar: View {
    struct Part: Hashable {
        let name: String
        let value: Double
        /// Nil for what is not used.
        let ink: ChartInk?
    }

    static let gap: CGFloat = 2

    let destination: PanelDestination
    let parts: [Part]
    var height: CGFloat = 8
    let format: (Double) -> String
    @Environment(\.isChartPaused) private var isPaused

    var body: some View {
        GeometryReader { proxy in
            let shown = parts.filter { $0.value.isFinite && $0.value > 0 }
            let widths = Self.widths(shown.map(\.value), in: proxy.size.width)
            HStack(spacing: Self.gap) {
                ForEach(Array(zip(shown, widths).enumerated()), id: \.offset) { index, part in
                    Color.clear.frame(width: part.1).background(
                        part.0.ink?.color(for: destination, isPaused: isPaused) ?? Cutaway.colors(for: destination).track)
                        .clipShape(Ends(isFirst: index == 0, isLast: index == shown.count - 1))
                }
            }
            // Nothing known is an empty track.
            .frame(width: proxy.size.width, height: height, alignment: .leading)
            .background { if shown.isEmpty { Capsule().fill(Cutaway.colors(for: destination).track) } }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(parts.map { "\($0.name) \(format($0.value))" }.joined(separator: ", "))
    }

    /// By share, but never so narrow that a part disappears.
    static func widths(_ values: [Double], in width: CGFloat, smallest: CGFloat = 3) -> [CGFloat] {
        let free = max(0, width - gap * CGFloat(max(0, values.count - 1)))
        let total = values.reduce(0, +)
        guard total > 0, free > smallest * CGFloat(values.count) else { return values.map { _ in free / CGFloat(max(1, values.count)) } }
        let small = values.map { CGFloat($0 / total) * free < smallest }
        let left = free - smallest * CGFloat(small.filter { $0 }.count)
        let rest = zip(values, small).reduce(0) { $1.1 ? $0 : $0 + $1.0 }
        return zip(values, small).map { $1 ? smallest : CGFloat($0 / rest) * left }
    }

    /// Round at both ends of the bar and nearly square between the parts.
    private struct Ends: Shape {
        let isFirst: Bool
        let isLast: Bool

        func path(in rect: CGRect) -> Path {
            let left: CGFloat = isFirst ? 4 : 1, right: CGFloat = isLast ? 4 : 1
            return Path(Painter.rounded(rect, topLeft: left, topRight: right, bottomRight: right, bottomLeft: left))
        }
    }
}
