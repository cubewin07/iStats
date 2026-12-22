import SwiftUI
import iStatsCore

private func diskVerdict(_ reading: LiveReading<DiskSample>) -> MetricVerdict {
    VerdictEvaluator.evaluateDisk(reading.sample, standard: reading.byteStandard)
}

private struct NoVolumesView: View {
    var body: some View {
        PopoverEmptyState(
            systemName: "internaldrive",
            title: "No volumes found",
            message: "macOS did not report any mounted volumes."
        )
    }
}

// MARK: - Overview

struct DiskPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    var sample: DiskSample?

    var body: some View {
        LivePopover(
            .disk, coordinator: coordinator, preferences: preferences, sample: sample,
            verdict: diskVerdict
        ) { reading in
            DiskSummaryView(
                sample: reading.sample,
                history: reading.history,
                byteStandard: reading.byteStandard,
                refreshInterval: reading.interval
            )
        }
    }
}

// MARK: - Storage Ring

struct DiskStorageRingPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .disk, title: "Storage", coordinator: coordinator, preferences: preferences,
            verdict: diskVerdict
        ) { reading in
            if let volume = reading.sample.bootVolume {
                HStack(spacing: 16) {
                    RingGauge(fraction: volume.usedFraction, color: volume.fillColor) {
                        RingCaption(
                            value: volume.usedFraction.map { PopoverFormat.percent($0 * 100) },
                            caption: "used"
                        )
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(volume.name) used")
                    .accessibilityValue(volume.usageText(standard: reading.byteStandard))

                    VStack(alignment: .leading, spacing: 8) {
                        Text(volume.name)
                            .font(PopoverFont.title)
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        KeyValueRow("Free", value: volume.freeText(reading.byteStandard))
                        KeyValueRow("Used", value: VolumeCapacity.size(volume.used, reading.byteStandard))
                        KeyValueRow("Total", value: VolumeCapacity.size(volume.total, reading.byteStandard))
                    }
                }
                .popoverCard()

                if reading.sample.volumes.count > 1 {
                    CollapsibleSection(title: "All volumes", count: reading.sample.volumes.count) {
                        VolumeList(volumes: reading.sample.volumes, byteStandard: reading.byteStandard)
                    }
                }
            } else {
                NoVolumesView()
            }

            DiskActivityTiles(sample: reading.sample, byteStandard: reading.byteStandard)
        }
    }
}

// MARK: - Storage Tanks

/// Every volume's fill level, ready to open in Finder.
struct DiskStorageTanksPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .disk, title: "Volumes", coordinator: coordinator, preferences: preferences,
            verdict: diskVerdict
        ) { reading in
            if let volume = reading.sample.bootVolume {
                HeroReadout(
                    label: "Free on \(volume.name)",
                    value: volume.freeText(reading.byteStandard),
                    detail: volume.usageText(standard: reading.byteStandard)
                ) {
                    DiskStorageTankIllustrationView(
                        sample: reading.sample, byteStandard: reading.byteStandard, width: 48, height: 78
                    )
                }
                .popoverCard()

                VStack(alignment: .leading, spacing: 6) {
                    PopoverSectionHeader("Volumes", trailing: "Click to open in Finder")
                    VolumeList(volumes: reading.sample.volumes, byteStandard: reading.byteStandard)
                }
            } else {
                NoVolumesView()
            }
        }
    }
}

// MARK: - Activity LEDs

/// Read and write lights with the speeds behind them.
struct DiskActivityLEDsPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .disk, title: "Disk Activity", coordinator: coordinator, preferences: preferences,
            verdict: diskVerdict
        ) { reading in
            if let io = reading.sample.io {
                HStack(spacing: 8) {
                    ActivityLight(
                        label: "Read", bytesPerSecond: io.bytesReadPerSec, operations: io.readOpsPerSec,
                        color: PopoverPalette.series1, byteStandard: reading.byteStandard
                    )
                    ActivityLight(
                        label: "Write", bytesPerSecond: io.bytesWrittenPerSec, operations: io.writeOpsPerSec,
                        color: PopoverPalette.series2, byteStandard: reading.byteStandard
                    )
                }
                DiskTrendCard(history: reading.history, interval: reading.interval, byteStandard: reading.byteStandard, height: 72)
            } else {
                PopoverEmptyState(
                    systemName: "internaldrive",
                    title: "Disk activity not reported",
                    message: "macOS did not provide read and write counters for this disk."
                )
            }
        }
    }
}

/// A lamp that also says in words whether it is lit, with the speed behind it.
private struct ActivityLight: View {
    let label: String
    let bytesPerSecond: Double
    let operations: Double
    let color: Color
    let byteStandard: Units.ByteUnitStandard

    private var isActive: Bool { bytesPerSecond > 0 || operations > 0 }

    private var speed: String {
        Units.formatDiskRate(bytesPerSecond, standard: byteStandard, fractionDigits: 1)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ZStack {
                Circle().fill(isActive ? color : PopoverPalette.track)
                if isActive {
                    Circle().fill(Color.white.opacity(0.55)).frame(width: 5, height: 5)
                }
            }
            .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(label): \(isActive ? "active" : "idle")")
                    .font(PopoverFont.section)
                    .foregroundColor(.primary)
                Text(speed)
                    .font(PopoverFont.value)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(String(format: "%.0f operations/s", operations))
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .popoverCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(isActive ? "Active" : "Idle"), \(speed)")
    }
}

// MARK: - History

struct DiskHistoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .disk, title: "Disk History", coordinator: coordinator, preferences: preferences,
            verdict: diskVerdict
        ) { reading in
            DiskActivityTiles(sample: reading.sample, byteStandard: reading.byteStandard)
            DiskTrendCard(history: reading.history, interval: reading.interval, byteStandard: reading.byteStandard, height: 96)
            if let volume = reading.sample.bootVolume {
                MeterRow(
                    volume.name,
                    value: "\(volume.freeText(reading.byteStandard)) free",
                    fraction: volume.usedFraction,
                    color: volume.fillColor
                )
                .popoverCard()
            }
        }
    }
}
