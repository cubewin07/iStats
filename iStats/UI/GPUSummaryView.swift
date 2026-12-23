import SwiftUI
import iStatsCore

/// GPU overview: load, engines, memory, trend, and hardware facts on demand.
public struct GPUSummaryView: View {
    public let sample: GPUSample?
    public let history: [Sample<GPUSample>]
    public let temperatureUnit: Units.TemperatureUnit
    public let byteStandard: Units.ByteUnitStandard
    public let refreshInterval: TimeInterval

    public init(
        sample: GPUSample? = nil,
        history: [Sample<GPUSample>] = [],
        temperatureUnit: Units.TemperatureUnit = .celsius,
        byteStandard: Units.ByteUnitStandard = .iec,
        refreshInterval: TimeInterval = 2.0
    ) {
        self.sample = sample
        self.history = history
        self.temperatureUnit = temperatureUnit
        self.byteStandard = byteStandard
        self.refreshInterval = refreshInterval
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PopoverMetrics.sectionSpacing) {
            if let sample = sample {
                VStack(alignment: .leading, spacing: 10) {
                    HeroReadout(
                        label: "GPU load",
                        value: sample.utilization.map { String(format: "%.1f%%", $0) },
                        detail: sample.hardwareName
                    ) {
                        GPUDieIllustrationView(
                            sample: sample,
                            temperatureUnit: temperatureUnit,
                            byteStandard: byteStandard,
                            size: 58,
                            showPills: false
                        )
                    }
                    if sample.rendererUtilization != nil || sample.tilerUtilization != nil {
                        GPUEngineMeters(sample: sample)
                    }
                }
                .popoverCard()

                GPUHeatPowerTiles(sample: sample, temperatureUnit: temperatureUnit)

                if sample.utilization != nil {
                    GPUTrendCard(history: history, interval: refreshInterval)
                }

                GPUMemoryCard(sample: sample, byteStandard: byteStandard)

                if sample.hasHardwareDetails {
                    CollapsibleSection(title: "Hardware & displays") {
                        GPUHardwareCard(sample: sample)
                    }
                }
            } else {
                PopoverEmptyState(systemName: MetricCategory.gpu.popoverIconName, title: "Waiting for the first GPU reading")
            }
        }
    }
}

// MARK: - Shared GPU Pieces

extension GPUSample {
    /// Device name with core count when known, such as "Apple M3 Pro, 18 cores".
    var hardwareName: String? {
        let cores = coreCount.flatMap { $0 > 0 ? PopoverFormat.count($0, "core") : nil }
        let parts = [deviceName, cores].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    var hasHardwareDetails: Bool {
        deviceName != nil || coreCount != nil || metalFeatureSet != nil || supportsRaytracing != nil
            || recoveryCount != nil || !(displayDescriptions ?? []).isEmpty
    }
}

struct GPUEngineMeters: View {
    let sample: GPUSample

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MeterRow(
                "Renderer (3D and compute)",
                value: sample.rendererUtilization.map(PopoverFormat.percent),
                fraction: sample.rendererUtilization.map { $0 / 100 },
                color: PopoverPalette.series1
            )
            MeterRow(
                "Tiler (geometry)",
                value: sample.tilerUtilization.map(PopoverFormat.percent),
                fraction: sample.tilerUtilization.map { $0 / 100 },
                color: PopoverPalette.series2
            )
        }
    }
}

/// Temperature and power tiles. Hidden when the Mac reports neither.
struct GPUHeatPowerTiles: View {
    let sample: GPUSample
    let temperatureUnit: Units.TemperatureUnit

    var body: some View {
        if sample.tempCelsius != nil || sample.powerWatts != nil {
            StatTileRow {
                StatTile(
                    "Temperature",
                    value: sample.tempCelsius.map { Units.formatTemperature($0, unit: temperatureUnit, fractionDigits: 0) }
                )
                StatTile("Power", value: sample.powerWatts.map(PopoverFormat.watts))
            }
        }
    }
}

struct GPUTrendCard: View {
    let history: [Sample<GPUSample>]
    let interval: TimeInterval
    var height: CGFloat = 56

    var body: some View {
        TrendCard(
            "GPU load",
            series: [TrendSeries("Load", points: history.trend { $0.utilization }, color: PopoverPalette.series1)],
            range: 0...100,
            interval: interval,
            height: height,
            format: PopoverFormat.percent
        )
    }
}

/// Graphics memory against the limit Metal recommends.
struct GPUMemoryCard: View {
    let sample: GPUSample
    let byteStandard: Units.ByteUnitStandard

    private func bytes(_ value: UInt64) -> String {
        Units.formatBytes(value, standard: byteStandard, fractionDigits: 1)
    }

    var body: some View {
        if sample.memoryUsed != nil || sample.allocatedMemory != nil {
            VStack(alignment: .leading, spacing: 7) {
                PopoverSectionHeader(
                    "Graphics memory",
                    trailing: sample.isUnifiedMemory == true ? "Shared with the CPU" : nil
                )
                if let used = sample.memoryUsed, let limit = sample.recommendedMaxMemory, limit > 0 {
                    MeterRow(
                        "In use",
                        value: "\(bytes(used)) of \(bytes(limit))",
                        fraction: Double(used) / Double(limit),
                        color: PopoverPalette.series1
                    )
                } else {
                    KeyValueRow("In use", value: sample.memoryUsed.map(bytes))
                }
                if let allocated = sample.allocatedMemory {
                    KeyValueRow("Reserved by apps", value: bytes(allocated))
                }
            }
            .popoverCard()
        }
    }
}

/// Facts about the GPU. Rows only appear for values the driver reports.
struct GPUHardwareCard: View {
    let sample: GPUSample

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let name = sample.deviceName { KeyValueRow("Chip", value: name) }
            if let cores = sample.coreCount { KeyValueRow("GPU cores", value: "\(cores)") }
            if let metal = sample.metalFeatureSet { KeyValueRow("Metal support", value: metal) }
            if let rayTracing = sample.supportsRaytracing {
                KeyValueRow("Ray tracing", value: rayTracing ? "Supported" : "Not supported")
            }
            if let recoveries = sample.recoveryCount {
                KeyValueRow("Driver recoveries", value: recoveries == 0 ? "None" : "\(recoveries)")
            }
            if let displays = sample.displayDescriptions, !displays.isEmpty {
                Divider()
                PopoverSectionHeader(PopoverFormat.count(displays.count, "display"))
                ForEach(Array(displays.enumerated()), id: \.offset) { _, display in
                    HStack(spacing: 6) {
                        Image(systemName: "display")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                            .accessibilityHidden(true)
                        Text(display)
                            .font(PopoverFont.row)
                            .foregroundColor(.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .popoverCard()
    }
}
