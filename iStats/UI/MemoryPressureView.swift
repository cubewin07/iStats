import SwiftUI
import iStatsCore

/// Visual badge component displaying the current memory pressure level with semantic status color.
public struct MemoryPressureBadgeView: View {
    public let pressure: MemoryPressure

    public init(pressure: MemoryPressure) {
        self.pressure = pressure
    }

    public var body: some View {
        PopoverStatusBadge(
            text: pressure.displayName,
            iconName: pressure.statusLevel.iconName,
            color: pressure.statusLevel.textColor
        )
    }
}

extension MemoryPressure {
    var statusLevel: StatusLevel {
        switch self {
        case .normal: return .fine
        case .warning: return .warning
        case .critical: return .critical
        }
    }
}

/// Alert banner surfaced when memory pressure reaches warning or critical state.
public struct MemoryPressureAlertBanner: View {
    public let pressure: MemoryPressure

    public init(pressure: MemoryPressure) {
        self.pressure = pressure
    }

    public var body: some View {
        if pressure.isElevated {
            PopoverNote(
                title: pressure == .critical ? "Memory is critically low" : "Memory pressure is high",
                message: pressure == .critical
                    ? "The Mac is out of usable memory. Close apps you are not using."
                    : "macOS is compressing memory to make room. Apps may feel slower.",
                level: pressure.statusLevel
            )
        }
    }
}

// MARK: - Memory Breakdown

extension MemorySample {
    /// Memory used by apps. Falls back to used minus wired and compressed when the sampler does
    /// not report it directly.
    var resolvedAppMemory: UInt64 {
        if let appMemory = appMemory { return appMemory }
        let overhead = wired + compressed
        return used >= overhead ? used - overhead : used
    }

    var usedPercent: Double {
        total > 0 ? Double(used) / Double(total) * 100.0 : 0
    }

    /// The pools macOS divides physical memory into, in a fixed color order.
    func segments(standard: Units.ByteUnitStandard) -> [BarSegment] {
        let pools: [(String, UInt64, Color)] = [
            ("Apps", resolvedAppMemory, PopoverPalette.series1),
            ("Wired", wired, PopoverPalette.series2),
            ("Compressed", compressed, PopoverPalette.series3),
            ("Cached files", cached, PopoverPalette.series4),
            ("Free", free, Color.primary.opacity(0.18))
        ]
        return pools.map { name, bytes, color in
            BarSegment(
                label: name,
                value: Double(bytes),
                text: Units.formatBytes(bytes, standard: standard, fractionDigits: 1),
                color: color
            )
        }
    }
}

/// Segmented bar plus a row per pool, each with its size and share.
struct MemoryCompositionCard: View {
    let sample: MemorySample
    let byteStandard: Units.ByteUnitStandard

    var body: some View {
        let segments = sample.segments(standard: byteStandard)
        let sum = max(segments.reduce(0.0) { $0 + $1.value }, 1)
        VStack(alignment: .leading, spacing: 7) {
            PopoverSectionHeader("What is in memory")
            SegmentedBar(segments: segments)
                .padding(.bottom, 2)
            ForEach(segments) { segment in
                KeyValueRow(
                    segment.label,
                    value: segment.text,
                    secondary: PopoverFormat.percent(segment.value / sum * 100),
                    swatch: segment.color
                )
            }
        }
        .popoverCard()
    }
}

/// Swap use in plain words, with sizes when the system reports them.
struct MemorySwapRow: View {
    let sample: MemorySample
    let byteStandard: Units.ByteUnitStandard

    private var value: String {
        guard sample.swapUsed > 0 else { return "Not in use" }
        let used = Units.formatBytes(sample.swapUsed, standard: byteStandard, fractionDigits: 1)
        guard let total = sample.swapTotal, total > 0 else { return used }
        return "\(used) of \(Units.formatBytes(total, standard: byteStandard, fractionDigits: 1))"
    }

    var body: some View {
        KeyValueRow("Swap on disk", value: value)
    }
}

struct MemoryTrendCard: View {
    let history: [Sample<MemorySample>]
    let interval: TimeInterval
    var height: CGFloat = 56

    var body: some View {
        TrendCard(
            "Memory used",
            series: [TrendSeries("Used", points: history.trend { $0.total > 0 ? $0.usedPercent : nil }, color: PopoverPalette.series1)],
            range: 0...100,
            interval: interval,
            height: height,
            format: PopoverFormat.percent
        )
    }
}

// MARK: - Memory Summary

/// Memory overview: how much is used, whether macOS is struggling, and what is using it.
public struct MemorySummaryView: View {
    public let sample: MemorySample?
    public let history: [Sample<MemorySample>]
    public let byteStandard: Units.ByteUnitStandard
    public let refreshInterval: TimeInterval

    public init(
        sample: MemorySample? = nil,
        history: [Sample<MemorySample>] = [],
        byteStandard: Units.ByteUnitStandard = .iec,
        refreshInterval: TimeInterval = 2.0
    ) {
        self.sample = sample
        self.history = history
        self.byteStandard = byteStandard
        self.refreshInterval = refreshInterval
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PopoverMetrics.sectionSpacing) {
            if let sample = sample {
                MemoryPressureAlertBanner(pressure: sample.pressure)

                VStack(alignment: .leading, spacing: 8) {
                    HeroReadout(
                        label: "Memory used",
                        value: Units.formatBytes(sample.used, standard: byteStandard, fractionDigits: 1),
                        detail: "\(PopoverFormat.percent(sample.usedPercent)) of \(Units.formatBytes(sample.total, standard: byteStandard, fractionDigits: 0))"
                    ) {
                        MemoryStickIllustrationView(sample: sample, height: 58, width: 28, showLabels: false)
                    }
                    Divider()
                    KeyValueRow("Pressure", value: sample.pressure.displayName)
                    MemorySwapRow(sample: sample, byteStandard: byteStandard)
                }
                .popoverCard()

                MemoryCompositionCard(sample: sample, byteStandard: byteStandard)

                MemoryTrendCard(history: history, interval: refreshInterval)
            } else {
                PopoverEmptyState(systemName: MetricCategory.memory.popoverIconName, title: "Waiting for the first memory reading")
            }
        }
    }
}
