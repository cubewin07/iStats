import SwiftUI
import iStatsCore

/// CPU overview: total load, how it splits, recent trend and every core.
public struct CPUSummaryView: View {
    public let sample: CPUSample?
    public let history: [Sample<CPUSample>]
    public let refreshInterval: TimeInterval

    public init(
        sample: CPUSample? = nil,
        history: [Sample<CPUSample>] = [],
        refreshInterval: TimeInterval = 2.0
    ) {
        self.sample = sample
        self.history = history
        self.refreshInterval = refreshInterval
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PopoverMetrics.sectionSpacing) {
            if let sample = sample {
                VStack(alignment: .leading, spacing: 10) {
                    HeroReadout(
                        label: "Total load",
                        value: String(format: "%.1f%%", sample.totalUsage),
                        detail: sample.frequencyHz.flatMap { $0 > 0 ? "Running at \(Units.formatFrequencyHz($0))" : nil }
                    ) {
                        CPUDieIllustrationView(sample: sample, size: 58, showLabels: false)
                    }
                    CPUSplitView(sample: sample)
                }
                .popoverCard()

                CPUTrendCard(history: history, interval: refreshInterval)

                if !sample.perCore.isEmpty {
                    CPUCoresCard(sample: sample)
                }

                CollapsibleSection(title: "Load & uptime") {
                    VStack(alignment: .leading, spacing: 8) {
                        CPULoadTiles(sample: sample)
                        KeyValueRow("Mac has been running", value: Units.formatUptime(ProcessInfo.processInfo.systemUptime))
                            .popoverCard(padding: 8, radius: PopoverMetrics.tileRadius)
                    }
                }
            } else {
                PopoverEmptyState(systemName: MetricCategory.cpu.popoverIconName, title: "Waiting for the first CPU reading")
            }
        }
    }
}

// MARK: - Shared CPU Pieces

/// User, system and idle time as one bar with a labelled legend.
struct CPUSplitView: View {
    let sample: CPUSample

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SegmentedBar(segments: [
                BarSegment(label: "Apps", value: sample.user, text: PopoverFormat.percent(sample.user), color: PopoverPalette.series1),
                BarSegment(label: "System", value: sample.system, text: PopoverFormat.percent(sample.system), color: PopoverPalette.series2),
                BarSegment(label: "Idle", value: sample.idle, text: PopoverFormat.percent(sample.idle), color: PopoverPalette.track)
            ])
            KeyValueRow("Apps (user)", value: PopoverFormat.percent(sample.user), swatch: PopoverPalette.series1)
            KeyValueRow("macOS (system)", value: PopoverFormat.percent(sample.system), swatch: PopoverPalette.series2)
        }
    }
}

struct CPUTrendCard: View {
    let history: [Sample<CPUSample>]
    let interval: TimeInterval
    var height: CGFloat = 56

    var body: some View {
        TrendCard(
            "Total load",
            series: [TrendSeries("Total", points: history.trend { $0.totalUsage }, color: PopoverPalette.series1)],
            range: 0...100,
            interval: interval,
            height: height,
            format: PopoverFormat.percent
        )
    }
}

/// One bar per core, grouped by core type. Hover a bar for its exact load.
struct CPUCoresCard: View {
    let sample: CPUSample

    private struct CoreGroup: Identifiable {
        let id: Int
        let name: String
        let shortName: String
        let color: Color
        let average: Double
        let cores: [(index: Int, load: Double)]
    }

    private var groups: [CoreGroup] {
        let kinds: [(CPUCoreType, String, String, Color)] = [
            (.efficiency, "Efficiency", "E", PopoverPalette.series3),
            (.performance, "Performance", "P", PopoverPalette.series1),
            (.standard, "Cores", "Core", PopoverPalette.series1)
        ]
        return kinds.enumerated().compactMap { offset, kind in
            let cores = sample.perCore.enumerated()
                .filter { sample.coreType(at: $0.offset) == kind.0 }
                .map { (index: $0.offset, load: $0.element) }
            guard !cores.isEmpty else { return nil }
            let average = cores.reduce(0.0) { $0 + $1.load } / Double(cores.count)
            return CoreGroup(id: offset, name: kind.1, shortName: kind.2, color: kind.3, average: average, cores: cores)
        }
    }

    private var busiest: (index: Int, load: Double)? {
        sample.perCore.enumerated().max { $0.element < $1.element }.map { (index: $0.offset, load: $0.element) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PopoverSectionHeader(
                "Cores",
                trailing: busiest.map { "Busiest: core \($0.index + 1) at \(PopoverFormat.percent($0.load))" }
            )

            HStack(alignment: .bottom, spacing: 10) {
                ForEach(groups) { group in
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(group.cores, id: \.index) { core in
                            coreBar(core, in: group)
                        }
                    }
                }
            }
            .frame(height: 36)
            .accessibilityHidden(true)

            HStack(spacing: 14) {
                ForEach(groups) { group in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(group.color).frame(width: 8, height: 8)
                        Text("\(group.cores.count) \(group.name)")
                            .font(PopoverFont.caption)
                            .foregroundColor(.secondary)
                        Text(PopoverFormat.percent(group.average))
                            .font(PopoverFont.rowValue)
                            .foregroundColor(.primary)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
            }
        }
        .popoverCard()
    }

    private func coreBar(_ core: (index: Int, load: Double), in group: CoreGroup) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2).fill(PopoverPalette.track)
                RoundedRectangle(cornerRadius: 2)
                    .fill(group.color)
                    .frame(height: max(2, geo.size.height * CGFloat(min(max(core.load / 100.0, 0.0), 1.0))))
            }
        }
        .frame(maxWidth: 22)
        .help("\(group.shortName)-core \(core.index + 1): \(PopoverFormat.percent(core.load))")
    }
}

/// Load averages against the number of cores, which is what makes them meaningful.
struct CPULoadTiles: View {
    let sample: CPUSample

    var body: some View {
        if let load = sample.loadAverage {
            VStack(alignment: .leading, spacing: 6) {
                PopoverSectionHeader("Load average")
                StatTileRow {
                    StatTile("1 min", value: String(format: "%.2f", load.oneMinute))
                    StatTile("5 min", value: String(format: "%.2f", load.fiveMinute))
                    StatTile("15 min", value: String(format: "%.2f", load.fifteenMinute))
                }
                if !sample.perCore.isEmpty {
                    Text(explanation(load.oneMinute, cores: sample.perCore.count))
                        .font(PopoverFont.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            KeyValueRow("Load average", value: nil)
        }
    }

    private func explanation(_ load: Double, cores: Int) -> String {
        load > Double(cores)
            ? "Load is above \(cores), the number of cores, so some work is waiting."
            : "Below \(cores), the number of cores, so there is room for more work."
    }
}
