import SwiftUI
import iStatsCore

/// Fan overview: speed, how hard the fans are working, trend and each fan.
public struct FanSummaryView: View {
    public let sample: FanSample?
    public let history: [Sample<FanSample>]
    public let refreshInterval: TimeInterval

    public init(sample: FanSample? = nil, history: [Sample<FanSample>] = [], refreshInterval: TimeInterval = 2.0) {
        self.sample = sample
        self.history = history
        self.refreshInterval = refreshInterval
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PopoverMetrics.sectionSpacing) {
            if let sample = sample {
                if let fastest = sample.fastest {
                    FanHero(sample: sample, fastest: fastest, illustrationSize: 60)
                        .popoverCard()
                    FanTrendCard(sample: sample, history: history, interval: refreshInterval)
                    FanMeterList(sample: sample)
                    FanControlRow()
                } else {
                    FanlessCard()
                }
            } else {
                PopoverEmptyState(systemName: MetricCategory.fan.popoverIconName, title: "Waiting for the first fan reading")
            }
        }
    }
}

// MARK: - Shared Fan Pieces

extension FanReading {
    /// Position between the fan's slowest and fastest speed, 0...1. `nil` when the Mac does not
    /// report a maximum, because there is nothing honest to compare against.
    var effort: Double? {
        guard let maxRPM = maxRPM, maxRPM > 0 else { return nil }
        let floor = minRPM ?? 0
        guard maxRPM > floor else { return min(Double(rpm) / Double(maxRPM), 1) }
        return min(max(Double(rpm - floor) / Double(maxRPM - floor), 0), 1)
    }
}

extension FanReading {
    /// Whole percent, truncated like the fan verdict so both always show the same number.
    var effortText: String? {
        effort.map { "\(Int($0 * 100))%" }
    }
}

extension FanSample {
    var fastest: FanReading? {
        fans.max { $0.rpm < $1.rpm }
    }
}

struct FanHero: View {
    let sample: FanSample
    let fastest: FanReading
    let illustrationSize: CGFloat

    private var detail: String {
        if fastest.rpm == 0 { return "Fans are stopped" }
        guard let effort = fastest.effortText else { return "Maximum speed not reported" }
        return "\(effort) of the way to full speed"
    }

    var body: some View {
        HeroReadout(
            label: sample.fans.count > 1 ? "Fastest fan" : "Fan speed",
            value: Units.formatRPM(fastest.rpm),
            detail: detail
        ) {
            FanBladesIllustrationView(sample: sample, size: illustrationSize)
        }
    }
}

struct FanTrendCard: View {
    let sample: FanSample
    let history: [Sample<FanSample>]
    let interval: TimeInterval
    var height: CGFloat = 56

    private static let colors = [PopoverPalette.series1, PopoverPalette.series2, PopoverPalette.series3, PopoverPalette.series4]

    private var series: [TrendSeries] {
        // More than four lines stop being readable, so larger sets show the fastest fan only.
        guard (2...Self.colors.count).contains(sample.fans.count) else {
            return [TrendSeries("Speed", points: history.trend { $0.fastest.map { Double($0.rpm) } }, color: Self.colors[0])]
        }
        return sample.fans.enumerated().map { index, fan in
            TrendSeries(
                fan.name,
                points: history.trend { $0.fans.indices.contains(index) ? Double($0.fans[index].rpm) : nil },
                color: Self.colors[index]
            )
        }
    }

    var body: some View {
        let series = self.series
        let maximum = sample.fans.compactMap(\.maxRPM).max().map(Double.init)
        TrendCard(
            "Fan speed",
            series: series,
            range: maximum.map { 0...max($0, 1) } ?? TrendCard.autoRange(series, floor: 1000),
            interval: interval,
            height: height,
            format: { Units.formatRPM(Int($0)) }
        )
    }
}

/// A meter per fan between its own slowest and fastest speed.
struct FanMeterList: View {
    let sample: FanSample

    var body: some View {
        BoundedList(count: sample.fans.count, rowHeight: 48) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(sample.fans.enumerated()), id: \.offset) { _, fan in
                    MeterRow(
                        fan.name,
                        value: Units.formatRPM(fan.rpm),
                        detail: Units.formatFanBounds(min: fan.minRPM, max: fan.maxRPM),
                        fraction: fan.effort,
                        color: PopoverPalette.series1
                    )
                }
            }
        }
        .popoverCard()
    }
}

struct FanControlRow: View {
    var body: some View {
        KeyValueRow("Speed control", value: "Automatic, by macOS")
            .popoverCard()
            .help(FanControlPolicy.readOnlyExplanation)
    }
}

struct FanlessCard: View {
    var body: some View {
        PopoverEmptyState(
            systemName: "leaf.fill",
            title: "This Mac has no fans",
            message: "It cools itself silently through its case, so there is no fan speed to show."
        )
    }
}
