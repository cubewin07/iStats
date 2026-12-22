import SwiftUI
import iStatsCore

// MARK: - Overview

struct CPUPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    var sample: CPUSample?

    var body: some View {
        LivePopover(
            .cpu, coordinator: coordinator, preferences: preferences, sample: sample,
            verdict: { VerdictEvaluator.evaluateCPU($0.sample) }
        ) { reading in
            CPUSummaryView(sample: reading.sample, history: reading.history, refreshInterval: reading.interval)
        }
    }
}

// MARK: - User / System

/// Who is using the processor: apps or macOS itself.
struct CPUUserSystemPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .cpu, title: "CPU: Apps vs System", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateCPU($0.sample) }
        ) { reading in
            VStack(alignment: .leading, spacing: 10) {
                HeroReadout(
                    label: "Total load",
                    value: String(format: "%.1f%%", reading.sample.totalUsage),
                    detail: "\(PopoverFormat.percent(reading.sample.idle)) idle"
                )
                CPUSplitView(sample: reading.sample)
            }
            .popoverCard()

            CPUUserSystemTrend(reading: reading)

            CPULoadTiles(sample: reading.sample)
        }
    }
}

private struct CPUUserSystemTrend: View {
    let reading: LiveReading<CPUSample>

    var body: some View {
        let series = [
            TrendSeries("Apps", points: reading.history.trend { $0.user }, color: PopoverPalette.series1),
            TrendSeries("System", points: reading.history.trend { $0.system }, color: PopoverPalette.series2)
        ]
        TrendCard(
            "Apps and system",
            series: series,
            range: TrendCard.autoRange(series, floor: 25),
            interval: reading.interval,
            height: 64,
            format: PopoverFormat.percent
        )
    }
}

// MARK: - Core Cluster

/// Efficiency and performance cores side by side.
struct CPUClusterPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .cpu, title: "CPU Cores", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateCPU($0.sample) }
        ) { reading in
            HeroReadout(
                label: "Total load",
                value: String(format: "%.1f%%", reading.sample.totalUsage),
                detail: PopoverFormat.count(reading.sample.perCore.count, "core")
            ) {
                CPUDieIllustrationView(sample: reading.sample, size: 58, showLabels: false)
            }
            .popoverCard()

            if let efficiency = reading.sample.efficiencyUsage, let performance = reading.sample.performanceUsage {
                StatTileRow {
                    StatTile(
                        "Efficiency cores",
                        value: PopoverFormat.percent(efficiency),
                        detail: "Light, background work",
                        swatch: PopoverPalette.series3,
                        fraction: efficiency / 100
                    )
                    StatTile(
                        "Performance cores",
                        value: PopoverFormat.percent(performance),
                        detail: "Demanding work",
                        swatch: PopoverPalette.series1,
                        fraction: performance / 100
                    )
                }

                TrendCard(
                    "Load by core type",
                    series: [
                        TrendSeries("Efficiency", points: reading.history.trend { $0.efficiencyUsage }, color: PopoverPalette.series3),
                        TrendSeries("Performance", points: reading.history.trend { $0.performanceUsage }, color: PopoverPalette.series1)
                    ],
                    range: 0...100,
                    interval: reading.interval,
                    format: PopoverFormat.percent
                )
            } else {
                CPUTrendCard(history: reading.history, interval: reading.interval)
            }

            if !reading.sample.perCore.isEmpty {
                CPUCoresCard(sample: reading.sample)
            }
        }
    }
}

// MARK: - History

struct CPUHistoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .cpu, title: "CPU History", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateCPU($0.sample) }
        ) { reading in
            HistoryStatTiles(
                points: reading.history.trend { $0.totalUsage },
                current: reading.sample.totalUsage,
                format: PopoverFormat.percent
            )
            CPUTrendCard(history: reading.history, interval: reading.interval, height: 96)
            CPUUserSystemTrend(reading: reading)
        }
    }
}

// MARK: - Shared History Tiles

/// Now, average and peak for one metric over the visible window.
struct HistoryStatTiles: View {
    let points: [TrendPoint]
    let current: Double?
    let format: (Double) -> String

    var body: some View {
        StatTileRow {
            StatTile("Now", value: current.map(format))
            StatTile("Average", value: TrendMath.average(points).map(format))
            StatTile("Peak", value: points.map(\.value).max().map(format))
        }
    }
}
