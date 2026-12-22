import SwiftUI
import iStatsCore

/// Fixed geometry of the timeline. Every lane, the axis and the playhead share it.
enum LaneMetrics {
    static let labelWidth: CGFloat = 72
    static let valueWidth: CGFloat = 80
    static let gap: CGFloat = 8
    static let barWidth: CGFloat = 2
    static let pitch: CGFloat = 3
    static let plotWidth = CGFloat(TimelineRange.barCount) * pitch
    static let plotX = labelWidth + gap

    static let restHeight: CGFloat = 44
    static let compactHeight: CGFloat = 28
    static let openPlotHeight: CGFloat = 66
    static let factsHeight: CGFloat = 76

    /// Height of all lanes together. It does not change when a lane opens.
    static func stackHeight(lanes count: Int) -> CGFloat {
        guard count > 0 else { return restHeight }
        return max(CGFloat(count) * restHeight, CGFloat(count - 1) * compactHeight + openPlotHeight + factsHeight)
    }

    static func bar(atX x: CGFloat) -> Int? {
        let offset = x - plotX
        guard offset >= -4, offset <= plotWidth + 4 else { return nil }
        return min(TimelineRange.barCount - 1, max(0, Int(offset / pitch)))
    }
}

/// One metric: name, bars, value.
struct LaneRow: View {
    let lane: LaneModel
    let title: String
    let value: String?
    let status: StatusLevel
    let playhead: Int?
    let height: CGFloat
    let isOpen: Bool
    let isQuiet: Bool

    var body: some View {
        HStack(spacing: LaneMetrics.gap) {
            Text(title)
                .font(isOpen ? Instrument.Typography.headlineStrong : Instrument.Typography.headline)
                .foregroundStyle(isQuiet ? Color.secondary : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: LaneMetrics.labelWidth, alignment: .leading)
            LaneBars(lane: lane, playhead: playhead)
                .frame(width: LaneMetrics.plotWidth, height: height - 8)
            Text(value ?? "—")
                .font(Instrument.Typography.laneValue)
                .foregroundStyle(value == nil ? Color.secondary : TraceColor.text(status))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: LaneMetrics.valueWidth, alignment: .trailing)
        }
        .frame(height: height)
        .contentShape(Rectangle())
    }
}

/// The bars of one lane. Solid is the average of a bar's time, the faint part its peak.
struct LaneBars: View {
    let lane: LaneModel
    let playhead: Int?

    private var isMirrored: Bool { lane.category == .network || lane.category == .disk }

    var body: some View {
        Canvas { context, size in
            let up = isMirrored ? (size.height / 2).rounded() : size.height
            let down = size.height - up
            for (index, bar) in lane.bars.enumerated() {
                let x = CGFloat(index) * LaneMetrics.pitch
                guard let bar else {
                    // Nothing recorded: a dot on the baseline keeps the time axis readable.
                    context.fill(Path(CGRect(x: x, y: up - 1, width: LaneMetrics.barWidth, height: 1)), with: .color(.primary.opacity(0.1)))
                    continue
                }
                let color = TraceColor.bar(bar.status)
                let isLater = playhead.map { index > $0 } ?? false
                context.opacity = isLater ? 0.35 : 1

                let height = max(1, up * lane.scale.fraction(bar.value))
                let peak = up * lane.scale.fraction(bar.peak)
                if peak > height + 1 {
                    context.fill(Path(CGRect(x: x, y: up - peak, width: LaneMetrics.barWidth, height: peak - height)), with: .color(color.opacity(0.3)))
                }
                context.fill(Path(CGRect(x: x, y: up - height, width: LaneMetrics.barWidth, height: height)), with: .color(color))
                if isMirrored, let secondary = bar.secondary {
                    let depth = down * lane.scale.fraction(secondary)
                    context.fill(Path(CGRect(x: x, y: up + 1, width: LaneMetrics.barWidth, height: max(0, depth - 1))), with: .color(color.opacity(0.55)))
                }
                context.opacity = 1
            }
        }
        .accessibilityHidden(true)
    }
}

/// Range choice on the left, then event ticks and the time under the plot.
struct TimeAxis: View {
    @Binding var range: TimelineRange
    let eventBars: Set<Int>
    let playhead: Int?
    let playheadTime: String?

    var body: some View {
        HStack(alignment: .top, spacing: LaneMetrics.gap) {
            HStack(spacing: Instrument.Space.s) {
                ForEach(TimelineRange.allCases) { option in
                    Button(option.shortTitle) { range = option }
                        .buttonStyle(.plain)
                        .foregroundStyle(option == range ? Color.primary : Color.secondary)
                        .fontWeight(option == range ? .semibold : .regular)
                        .help("Show the last \(option.title)")
                        .accessibilityAddTraits(option == range ? .isSelected : [])
                }
            }
            .frame(width: LaneMetrics.labelWidth, alignment: .leading)
            .padding(.top, 7)

            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for bar in eventBars {
                        let x = CGFloat(bar) * LaneMetrics.pitch
                        context.fill(Path(CGRect(x: x, y: 1, width: LaneMetrics.barWidth, height: 4)), with: .color(.primary.opacity(0.55)))
                    }
                }
                Group {
                    if let playhead, let playheadTime {
                        Text(playheadTime)
                            .foregroundStyle(.primary)
                            .fixedSize()
                            .position(
                                x: min(LaneMetrics.plotWidth - 34, max(34, CGFloat(playhead) * LaneMetrics.pitch)),
                                y: 14
                            )
                    } else {
                        HStack {
                            Text("\(range.title) ago")
                            Spacer()
                            Text("Now")
                        }
                        .foregroundStyle(.secondary)
                        .padding(.top, 7)
                    }
                }
            }
            .frame(width: LaneMetrics.plotWidth, height: 24)
            Spacer(minLength: 0)
        }
        .font(Instrument.Typography.micro)
        .frame(height: 24)
    }
}

extension TimelineRange {
    var shortTitle: String {
        switch self {
        case .tenMinutes: return "10m"
        case .hour: return "1h"
        case .day: return "24h"
        }
    }
}
