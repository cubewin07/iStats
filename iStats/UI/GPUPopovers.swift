import SwiftUI
import iStatsCore

// MARK: - Overview

struct GPUPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    var sample: GPUSample?

    var body: some View {
        LivePopover(
            .gpu, coordinator: coordinator, preferences: preferences, sample: sample,
            verdict: { VerdictEvaluator.evaluateGPU($0.sample) }
        ) { reading in
            GPUSummaryView(
                sample: reading.sample,
                history: reading.history,
                temperatureUnit: reading.temperatureUnit,
                byteStandard: reading.byteStandard,
                refreshInterval: reading.interval
            )
        }
    }
}

// MARK: - Load Ring

struct GPULoadRingPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .gpu, title: "GPU Load", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateGPU($0.sample) }
        ) { reading in
            HStack(spacing: 16) {
                RingGauge(
                    fraction: reading.sample.utilization.map { $0 / 100 },
                    color: PopoverPalette.series1
                ) {
                    RingCaption(value: reading.sample.utilization.map(PopoverFormat.percent), caption: "load")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("GPU load")
                .accessibilityValue(reading.sample.utilization.map(PopoverFormat.percent) ?? "Not reported")

                VStack(alignment: .leading, spacing: 8) {
                    KeyValueRow("Cores", value: reading.sample.coreCount.map(String.init))
                    KeyValueRow(
                        "Temp",
                        value: reading.sample.tempCelsius.map {
                            Units.formatTemperature($0, unit: reading.temperatureUnit, fractionDigits: 0)
                        }
                    )
                    KeyValueRow("Power", value: reading.sample.powerWatts.map(PopoverFormat.watts))
                    KeyValueRow(
                        "Memory",
                        value: reading.sample.memoryUsed.map {
                            Units.formatBytes($0, standard: reading.byteStandard, fractionDigits: 1)
                        }
                    )
                }
            }
            .popoverCard()

            GPUTrendCard(history: reading.history, interval: reading.interval)
        }
    }
}

// MARK: - Render & Compute Engines

struct GPUEnginePopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .gpu, title: "GPU Engines", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateGPU($0.sample) }
        ) { reading in
            VStack(alignment: .leading, spacing: 10) {
                HeroReadout(
                    label: "GPU load",
                    value: reading.sample.utilization.map { String(format: "%.1f%%", $0) },
                    detail: reading.sample.hardwareName
                )
                GPUEngineMeters(sample: reading.sample)
            }
            .popoverCard()

            if reading.sample.rendererUtilization != nil && reading.sample.tilerUtilization != nil {
                let series = [
                    TrendSeries("Renderer", points: reading.history.trend { $0.rendererUtilization }, color: PopoverPalette.series1),
                    TrendSeries("Tiler", points: reading.history.trend { $0.tilerUtilization }, color: PopoverPalette.series2)
                ]
                TrendCard(
                    "Engine load",
                    series: series,
                    range: TrendCard.autoRange(series, floor: 25),
                    interval: reading.interval,
                    height: 64,
                    format: PopoverFormat.percent
                )
            }

            GPUMemoryCard(sample: reading.sample, byteStandard: reading.byteStandard)
        }
    }
}

// MARK: - GPU Die

struct GPUDiePopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .gpu, title: "GPU Hardware", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateGPU($0.sample) }
        ) { reading in
            HeroReadout(
                label: "GPU load",
                value: reading.sample.utilization.map { String(format: "%.1f%%", $0) },
                detail: reading.sample.hardwareName
            ) {
                GPUDieIllustrationView(
                    sample: reading.sample,
                    temperatureUnit: reading.temperatureUnit,
                    byteStandard: reading.byteStandard,
                    size: 84,
                    showPills: false
                )
            }
            .popoverCard()

            GPUHeatPowerTiles(sample: reading.sample, temperatureUnit: reading.temperatureUnit)
            GPUMemoryCard(sample: reading.sample, byteStandard: reading.byteStandard)

            if reading.sample.hasHardwareDetails {
                GPUHardwareCard(sample: reading.sample)
            }
        }
    }
}

// MARK: - History

struct GPUHistoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .gpu, title: "GPU History", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateGPU($0.sample) }
        ) { reading in
            HistoryStatTiles(
                points: reading.history.trend { $0.utilization },
                current: reading.sample.utilization,
                format: PopoverFormat.percent
            )
            GPUTrendCard(history: reading.history, interval: reading.interval, height: 96)

            let temperature = TrendSeries("Temperature", points: reading.history.trend { $0.tempCelsius }, color: PopoverPalette.series2)
            if !temperature.points.isEmpty {
                TrendCard(
                    "GPU temperature",
                    series: [temperature],
                    range: ThermalScale.range(for: [temperature]),
                    interval: reading.interval,
                    height: 48,
                    format: { [unit = reading.temperatureUnit] in
                        Units.formatTemperature($0, unit: unit, fractionDigits: 0)
                    }
                )
            }
        }
    }
}
