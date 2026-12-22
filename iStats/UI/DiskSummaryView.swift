import SwiftUI
import AppKit
import iStatsCore

/// Disk overview: free space, activity, trend and each volume.
public struct DiskSummaryView: View {
    public let sample: DiskSample?
    public let history: [Sample<DiskSample>]
    public let byteStandard: Units.ByteUnitStandard
    public let refreshInterval: TimeInterval

    public init(
        sample: DiskSample? = nil,
        history: [Sample<DiskSample>] = [],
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
                if let volume = sample.bootVolume {
                    VStack(alignment: .leading, spacing: 8) {
                        HeroReadout(
                            label: "Free on \(volume.name)",
                            value: volume.freeText(byteStandard),
                            detail: volume.usageText(standard: byteStandard)
                        ) {
                            DiskStorageTankIllustrationView(sample: sample, byteStandard: byteStandard, width: 36, height: 58)
                        }
                        LevelMeter(fraction: volume.usedFraction, color: volume.fillColor)
                    }
                    .popoverCard()
                }

                DiskActivityTiles(sample: sample, byteStandard: byteStandard)

                if sample.io != nil {
                    DiskTrendCard(history: history, interval: refreshInterval, byteStandard: byteStandard)
                }

                if sample.volumes.count > 1 {
                    CollapsibleSection(title: "Volumes", count: sample.volumes.count) {
                        VolumeList(volumes: sample.volumes, byteStandard: byteStandard)
                    }
                }
            } else {
                PopoverEmptyState(systemName: MetricCategory.disk.popoverIconName, title: "Waiting for the first disk reading")
            }
        }
    }
}

// MARK: - Shared Disk Pieces

extension DiskSample {
    var bootVolume: VolumeCapacity? {
        volumes.first { $0.mountPoint == "/" } ?? volumes.first
    }
}

extension VolumeCapacity {
    var usedFraction: Double? {
        total > 0 ? Double(used) / Double(total) : nil
    }

    /// Same thresholds as the disk verdict: 85% is getting full, 95% is nearly out of space.
    var fillLevel: StatusLevel {
        guard let fraction = usedFraction else { return .fine }
        if fraction >= 0.95 { return .critical }
        if fraction >= 0.85 { return .elevated }
        return .fine
    }

    /// Neutral series color until space runs low, then the status color.
    var fillColor: Color {
        fillLevel == .fine ? PopoverPalette.series1 : fillLevel.fillColor
    }

    /// Whole gigabytes, but two decimals from a terabyte up, where rounding would hide
    /// hundreds of gigabytes.
    static func size(_ bytes: UInt64, _ standard: Units.ByteUnitStandard) -> String {
        Units.formatBytes(bytes, standard: standard, fractionDigits: bytes >= 1_000_000_000_000 ? 2 : 0)
    }

    func freeText(_ standard: Units.ByteUnitStandard) -> String {
        Self.size(free, standard)
    }

    func usageText(standard: Units.ByteUnitStandard) -> String {
        let sizes = "\(Self.size(used, standard)) of \(Self.size(total, standard)) used"
        return usedFraction.map { "\(sizes) (\(PopoverFormat.percent($0 * 100)))" } ?? sizes
    }
}

/// Read and write speed with operation counts.
struct DiskActivityTiles: View {
    let sample: DiskSample
    let byteStandard: Units.ByteUnitStandard

    private func operations(_ rate: Double) -> String {
        String(format: "%.0f operations/s", rate)
    }

    var body: some View {
        StatTileRow {
            StatTile(
                "Read",
                value: sample.io.map { Units.formatDiskRate($0.bytesReadPerSec, standard: byteStandard, fractionDigits: 1) },
                detail: sample.io.map { operations($0.readOpsPerSec) },
                swatch: PopoverPalette.series1
            )
            StatTile(
                "Write",
                value: sample.io.map { Units.formatDiskRate($0.bytesWrittenPerSec, standard: byteStandard, fractionDigits: 1) },
                detail: sample.io.map { operations($0.writeOpsPerSec) },
                swatch: PopoverPalette.series2
            )
        }
    }
}

struct DiskTrendCard: View {
    let history: [Sample<DiskSample>]
    let interval: TimeInterval
    let byteStandard: Units.ByteUnitStandard
    var height: CGFloat = 56

    var body: some View {
        let series = [
            TrendSeries("Read", points: history.trend { $0.io?.bytesReadPerSec }, color: PopoverPalette.series1),
            TrendSeries("Write", points: history.trend { $0.io?.bytesWrittenPerSec }, color: PopoverPalette.series2)
        ]
        TrendCard(
            "Disk activity",
            series: series,
            range: TrendCard.autoRange(series, floor: 100_000),
            interval: interval,
            height: height,
            format: { [byteStandard] in Units.formatDiskRate($0, standard: byteStandard, fractionDigits: 1) }
        )
    }
}

/// Every volume with its fill level. Click one to open it in Finder.
struct VolumeList: View {
    let volumes: [VolumeCapacity]
    let byteStandard: Units.ByteUnitStandard

    var body: some View {
        BoundedList(count: volumes.count, rowHeight: 52) {
            VStack(spacing: 4) {
                ForEach(volumes, id: \.mountPoint) { volume in
                    VolumeRow(volume: volume, byteStandard: byteStandard)
                }
            }
        }
        .popoverCard(padding: 6)
    }
}

private struct VolumeRow: View {
    let volume: VolumeCapacity
    let byteStandard: Units.ByteUnitStandard

    @State private var isHovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: volume.mountPoint)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(volume.name)
                        .font(PopoverFont.section)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if volume.fillLevel != .fine {
                        Image(systemName: volume.fillLevel.iconName)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(volume.fillLevel.textColor)
                    }
                    Spacer(minLength: 4)
                    Text("\(volume.freeText(byteStandard)) free")
                        .font(PopoverFont.rowValue)
                        .foregroundColor(.primary)
                        .layoutPriority(1)
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .opacity(isHovering ? 1 : 0.45)
                }
                LevelMeter(fraction: volume.usedFraction, color: volume.fillColor)
                Text(volume.usageText(standard: byteStandard))
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(isHovering ? 0.07 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Open \(volume.name) in Finder")
        .accessibilityLabel(volume.name)
        .accessibilityValue("\(volume.freeText(byteStandard)) free, \(volume.usageText(standard: byteStandard))")
        .accessibilityHint("Opens the volume in Finder")
    }
}
