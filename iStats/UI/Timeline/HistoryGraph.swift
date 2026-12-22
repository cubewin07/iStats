import SwiftUI
import iStatsCore

/// History of one metric in 60 bars. Pointing at it moves the playhead.
struct HistoryGraph: View {
    let lane: LaneModel
    let eventBars: Set<Int>
    @Binding var playhead: Int?

    static let height: CGFloat = 64
    private static let tickHeight: CGFloat = 6

    private var isMirrored: Bool { lane.category == .network || lane.category == .disk }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in draw(in: &context, size: size) }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        let bar = Int(point.x / proxy.size.width * CGFloat(TimelineRange.barCount))
                        set(min(TimelineRange.barCount - 1, max(0, bar)))
                    case .ended:
                        set(nil)
                    }
                }
        }
        .frame(height: Self.height + Self.tickHeight)
    }

    private func set(_ bar: Int?) {
        if playhead != bar { playhead = bar }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let pitch = size.width / CGFloat(TimelineRange.barCount)
        let width = pitch * 0.68
        let up = isMirrored ? (Self.height / 2).rounded() : Self.height
        let down = Self.height - up
        let tint = CategoryPalette.color(for: lane.category)

        for (index, bar) in lane.bars.enumerated() {
            let x = CGFloat(index) * pitch
            guard let bar else {
                // Nothing recorded: a dot on the baseline keeps the time axis readable.
                context.fill(Path(CGRect(x: x, y: up - 1, width: width, height: 1)), with: .color(.primary.opacity(0.15)))
                continue
            }
            let color = bar.status >= .warning ? TraceColor.problem(bar.status, for: lane.category) : tint
            context.opacity = playhead.map { index > $0 } == true ? 0.3 : 1
            let height = max(1.5, up * lane.scale.fraction(bar.value))
            let peak = up * lane.scale.fraction(bar.peak)
            if peak > height + 1 {
                context.fill(Path(CGRect(x: x, y: up - peak, width: width, height: peak - height)), with: .color(color.opacity(0.3)))
            }
            context.fill(Path(roundedRect: CGRect(x: x, y: up - height, width: width, height: height), cornerRadius: 1), with: .color(color))
            if isMirrored, let secondary = bar.secondary {
                let depth = max(1, down * lane.scale.fraction(secondary) - 1)
                context.fill(Path(roundedRect: CGRect(x: x, y: up + 1, width: width, height: depth), cornerRadius: 1), with: .color(color.opacity(0.5)))
            }
        }
        context.opacity = 1

        for bar in eventBars {
            context.fill(Path(CGRect(x: CGFloat(bar) * pitch, y: Self.height + 3, width: width, height: 3)), with: .color(.primary.opacity(0.5)))
        }
        if let playhead {
            let x = CGFloat(playhead) * pitch + width / 2
            context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: Self.height)), with: .color(.primary))
        }
    }
}

/// The time being looked at on the left, the range choice on the right.
struct HistoryHeader: View {
    @Binding var range: TimelineRange
    let playheadTime: String?

    var body: some View {
        HStack(spacing: Instrument.Space.l) {
            Text(playheadTime ?? range.spokenTitle)
                .foregroundStyle(playheadTime == nil ? Color.secondary : Color.primary)
            Spacer(minLength: 0)
            // A past moment needs the whole line; the pointer is on the graph then, not here.
            ForEach(playheadTime == nil ? TimelineRange.allCases : []) { option in
                Button(option.shortTitle) { range = option }
                    .buttonStyle(.plain)
                    .foregroundStyle(option == range ? Color.primary : Color.secondary)
                    .fontWeight(option == range ? .semibold : .regular)
                    .help(option.spokenTitle)
                    .accessibilityLabel(option.spokenTitle)
                    .accessibilityAddTraits(option == range ? .isSelected : [])
            }
        }
        .font(Instrument.Typography.caption)
        .monospacedDigit()
        .lineLimit(1)
        .frame(height: 18)
    }
}

extension TimelineRange {
    var spokenTitle: String {
        switch self {
        case .tenMinutes: return "Last 10 minutes"
        case .hour: return "Last hour"
        case .day: return "Last 24 hours"
        }
    }

    var shortTitle: String {
        switch self {
        case .tenMinutes: return "10m"
        case .hour: return "1h"
        case .day: return "24h"
        }
    }
}
