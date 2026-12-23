import SwiftUI
import iStatsCore

// MARK: - Overview

struct MemoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    var sample: MemorySample?

    var body: some View {
        LivePopover(
            .memory, coordinator: coordinator, preferences: preferences, sample: sample,
            verdict: { VerdictEvaluator.evaluateMemory($0.sample, standard: $0.byteStandard) }
        ) { reading in
            MemorySummaryView(
                sample: reading.sample,
                history: reading.history,
                byteStandard: reading.byteStandard,
                refreshInterval: reading.interval
            )
        }
    }
}

// MARK: - Composition

/// A donut of what fills physical memory.
struct MemoryCompositionPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .memory, title: "Memory Composition", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateMemory($0.sample, standard: $0.byteStandard) }
        ) { reading in
            let segments = reading.sample.segments(standard: reading.byteStandard)
            let sum = max(segments.reduce(0.0) { $0 + $1.value }, 1)

            VStack(spacing: 12) {
                SegmentedRing(segments: segments) {
                    RingCaption(
                        value: PopoverFormat.percent(reading.sample.usedPercent),
                        caption: "of \(Units.formatBytes(reading.sample.total, standard: reading.byteStandard, fractionDigits: 0))"
                    )
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Memory used")
                .accessibilityValue(PopoverFormat.percent(reading.sample.usedPercent))

                VStack(spacing: 6) {
                    ForEach(segments) { segment in
                        KeyValueRow(
                            segment.label,
                            value: segment.text,
                            secondary: PopoverFormat.percent(segment.value / sum * 100),
                            swatch: segment.color
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .popoverCard()

            PopoverNote(
                title: "Low free memory is normal",
                message: "macOS keeps recently used files cached and hands that space back the moment an app needs it."
            )
        }
    }
}

// MARK: - Allocation

/// Each memory pool on its own scale against total memory, with what it is for.
struct MemoryAllocationPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    private static let purposes = [
        "Apps": "Open apps and their data",
        "Wired": "Locked by macOS, cannot be moved",
        "Compressed": "Squeezed to avoid using disk",
        "Cached files": "Given back when apps need it",
        "Free": "Not used for anything yet"
    ]

    var body: some View {
        LivePopover(
            .memory, title: "Memory Allocation", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateMemory($0.sample, standard: $0.byteStandard) }
        ) { reading in
            HeroReadout(
                label: "Memory used",
                value: Units.formatBytes(reading.sample.used, standard: reading.byteStandard, fractionDigits: 1),
                detail: "\(PopoverFormat.percent(reading.sample.usedPercent)) of \(Units.formatBytes(reading.sample.total, standard: reading.byteStandard, fractionDigits: 0))"
            )
            .popoverCard()

            VStack(alignment: .leading, spacing: 10) {
                ForEach(reading.sample.segments(standard: reading.byteStandard)) { segment in
                    MeterRow(
                        segment.label,
                        value: segment.text,
                        detail: Self.purposes[segment.label],
                        fraction: reading.sample.total > 0 ? segment.value / Double(reading.sample.total) : nil,
                        color: segment.color
                    )
                }
            }
            .popoverCard()
        }
    }
}

// MARK: - Pressure & Swap

/// Whether the Mac has enough memory, and how much it leans on the disk.
struct MemoryPressurePopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .memory, title: "Memory Pressure", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateMemory($0.sample, standard: $0.byteStandard) }
        ) { reading in
            VStack(alignment: .leading, spacing: 8) {
                HeroReadout(label: "Pressure", value: reading.sample.pressure.displayName) {
                    SymbolTile(
                        systemName: reading.sample.pressure.statusLevel.iconName,
                        tint: reading.sample.pressure.statusLevel.textColor
                    )
                }
                PressureScale(pressure: reading.sample.pressure)
            }
            .popoverCard()

            VStack(alignment: .leading, spacing: 7) {
                PopoverSectionHeader("Making room")
                KeyValueRow(
                    "Compressed in memory",
                    value: Units.formatBytes(reading.sample.compressed, standard: reading.byteStandard, fractionDigits: 1)
                )
                MemorySwapRow(sample: reading.sample, byteStandard: reading.byteStandard)
                if let total = reading.sample.swapTotal, total > 0 {
                    LevelMeter(
                        fraction: Double(reading.sample.swapUsed) / Double(total),
                        color: PopoverPalette.series1
                    )
                }
                Text(
                    reading.sample.swapUsed > 0
                        ? "Some memory has been moved to disk, which is slower. It can stay there after pressure ends."
                        : "Nothing has been moved to disk."
                )
                .font(PopoverFont.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .popoverCard()

            MemoryTrendCard(history: reading.history, interval: reading.interval)
        }
    }
}

/// The three pressure levels with the current one marked.
private struct PressureScale: View {
    let pressure: MemoryPressure

    var body: some View {
        HStack(spacing: 4) {
            ForEach([MemoryPressure.normal, .warning, .critical], id: \.self) { level in
                VStack(spacing: 3) {
                    Capsule()
                        .fill(level == pressure ? level.statusLevel.fillColor : PopoverPalette.track)
                        .frame(height: 6)
                    Text(level.displayName)
                        .font(level == pressure ? PopoverFont.caption.weight(.semibold) : PopoverFont.caption)
                        .foregroundColor(level == pressure ? .primary : .secondary)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - History

struct MemoryHistoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .memory, title: "Memory History", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateMemory($0.sample, standard: $0.byteStandard) }
        ) { reading in
            let swap = TrendSeries("Swap", points: reading.history.trend { Double($0.swapUsed) }, color: PopoverPalette.series2)

            HistoryStatTiles(
                points: reading.history.trend { $0.usedPercent },
                current: reading.sample.usedPercent,
                format: PopoverFormat.percent
            )
            MemoryTrendCard(history: reading.history, interval: reading.interval, height: 96)
            TrendCard(
                "Swap on disk",
                series: [swap],
                range: TrendCard.autoRange([swap], floor: 1_073_741_824),
                interval: reading.interval,
                height: 48,
                format: { [standard = reading.byteStandard] value in
                    Units.formatBytes(UInt64(max(0, value)), standard: standard, fractionDigits: 1)
                }
            )
        }
    }
}
