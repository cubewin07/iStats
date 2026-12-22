import SwiftUI
import iStatsCore

/// One ring: a faint full circle and a round-capped arc for the value.
struct Ring: View {
    let category: MetricCategory
    /// 0 to 1, or `nil` when there is no reading.
    let fraction: Double?
    var status: StatusLevel = .fine
    let lineWidth: CGFloat

    var body: some View {
        // The color names the metric; it only changes when the value is a problem.
        let color = status >= .warning ? TraceColor.problem(status, for: category) : CategoryPalette.color(for: category)
        ZStack {
            Circle()
                .stroke(CategoryPalette.color(for: category).opacity(0.2), lineWidth: lineWidth)
            if let fraction {
                Circle()
                    .trim(from: 0, to: min(1, max(0.004, fraction)))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .padding(lineWidth / 2)
        .contentShape(RingBand(lineWidth: lineWidth))
        .accessibilityHidden(true)
    }
}

/// Only the band itself reacts to clicks, so nested rings stay separate targets.
private struct RingBand: Shape {
    let lineWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        Circle().path(in: rect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)).strokedPath(StrokeStyle(lineWidth: lineWidth + 3))
    }
}
