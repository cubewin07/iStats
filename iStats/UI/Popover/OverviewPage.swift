import SwiftUI
import iStatsCore

/// Home: one row per category with a context line, sparkline and value.
struct OverviewPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    let onSelect: (MetricCategory) -> Void

    @MainActor
    static func tiles(coordinator: MetricsCoordinator, preferences: PreferencesStore) -> [OverviewTileModel] {
        let hasBattery = coordinator.latestPower?.value.hasBattery ?? true
        let units = OverviewUnitPreferences(
            temperatureUnit: preferences.temperatureUnit,
            networkUnit: preferences.networkUnit,
            byteUnitStandard: preferences.byteUnitStandard
        )
        return PanelDestination.pageCategories(enabled: preferences.enabledCategories, hasBattery: hasBattery).map {
            OverviewTileModel.make(
                category: $0,
                store: coordinator.store,
                availability: coordinator.categoryAvailability[$0],
                hasBattery: hasBattery,
                units: units,
                sparkMaxPoints: 30
            )
        }
    }

    @MainActor
    static func verdict(
        tiles: [OverviewTileModel],
        coordinator: MetricsCoordinator,
        preferences: PreferencesStore
    ) -> HealthVerdict {
        var top: [MetricCategory: String] = [:]
        let processes = coordinator.latestProcesses?.value
        if let app = processes?.busyCPU.first {
            top[.cpu] = "\(app.name) is using \(Int(app.cpuPercent.rounded()))%"
        }
        if let app = processes?.topMemory.first {
            top[.memory] = "\(app.name) is using \(Units.formatBytes(app.memoryBytes, standard: preferences.byteUnitStandard, fractionDigits: 1))"
        }
        return HealthVerdict.make(tiles: tiles, topProcess: top, isPaused: coordinator.isSamplingPaused)
    }

    var body: some View {
        let tiles = Self.tiles(coordinator: coordinator, preferences: preferences)
        VStack(spacing: 0) {
            if tiles.isEmpty {
                PageNotice(systemImage: "square.grid.2x2", text: "No categories are turned on. Turn one on in Settings.")
            }
            ForEach(tiles) { tile in
                OverviewRow(tile: tile, value: value(for: tile), context: context(for: tile)) {
                    onSelect(tile.category)
                }
            }
        }
    }

    // MARK: - Row content

    private func value(for tile: OverviewTileModel) -> (primary: String, secondary: String?) {
        guard tile.hasData else { return ("—", nil) }
        switch tile.category {
        case .memory:
            if let sample = coordinator.latestMemory?.value {
                return (Units.formatBytes(sample.used, standard: preferences.byteUnitStandard, fractionDigits: 1), nil)
            }
        case .network:
            if let sample = coordinator.latestNetwork?.value {
                return ("↓ " + rate(sample.totalBytesInPerSec), "↑ " + rate(sample.totalBytesOutPerSec))
            }
        case .disk:
            if let boot = coordinator.latestDisk?.value.volumes.first {
                return (Units.formatBytes(boot.free, standard: preferences.byteUnitStandard, fractionDigits: 0), "free")
            }
        default:
            break
        }
        let unit = tile.unit == "%" || tile.unit.hasPrefix("°") ? tile.unit : (tile.unit.isEmpty ? "" : " \(tile.unit)")
        return (tile.headline + unit, nil)
    }

    private func rate(_ bytes: Double) -> String {
        Units.formatCompactRate(bytes, unit: preferences.networkUnit, standard: preferences.byteUnitStandard)
    }

    private func context(for tile: OverviewTileModel) -> String? {
        if case .unavailable(let reason) = tile.availability { return reason }
        let processes = coordinator.latestProcesses?.value
        switch tile.category {
        case .cpu:
            return processes?.busyCPU.first.map { "\($0.name) \(Int($0.cpuPercent.rounded()))%" }
        case .memory:
            return coordinator.latestMemory.map { "Pressure \($0.value.pressure.displayName.lowercased())" }
        case .gpu:
            return coordinator.latestGPU?.value.coreCount.map { "\($0) cores" }
        case .thermal:
            if let fans = coordinator.latestFan?.value.fans, !fans.isEmpty {
                let fastest = fans.map(\.rpm).max() ?? 0
                return fastest == 0 ? "Fans off" : "Fans \(Units.formatRPM(fastest))"
            }
            return coordinator.latestThermal?.value.pressure?.displayName
        case .network:
            let sample = coordinator.latestNetwork?.value
            let link = sample?.wifiDetails?.ssid ?? sample?.primaryType?.displayName
            let latency = sample?.connectionHealth?.latencyMs.map { "\(Int($0.rounded())) ms" }
            let parts = [link, latency].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .disk:
            return coordinator.latestDisk?.value.io.map {
                "R \(rate($0.bytesReadPerSec)) · W \(rate($0.bytesWrittenPerSec))"
            }
        case .power:
            guard let sample = coordinator.latestPower?.value else { return nil }
            if let time = sample.timeRemaining, time > 0 {
                return "\(Units.formatUptime(time)) " + (sample.state == .charging ? "to full" : "left")
            }
            return sample.hasBattery ? sample.variant.displayName : "AC power"
        case .fan:
            return nil
        }
    }
}

private struct OverviewRow: View {
    let tile: OverviewTileModel
    let value: (primary: String, secondary: String?)
    let context: String?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Hairline()
                HStack(spacing: Instrument.Space.m) {
                    Image(systemName: tile.symbolName)
                        .font(Instrument.Typography.icon(Instrument.Icon.medium))
                        .foregroundStyle(tile.status >= .warning ? CategoryPalette.statusColor(for: tile.status) : .secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tile.category.pageTitle(hasBattery: tile.displayName != "Power"))
                            .font(Instrument.Typography.headlineStrong)
                        if let context {
                            Text(context)
                                .font(Instrument.Typography.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Sparkline(values: tile.spark, color: tile.status >= .warning ? CategoryPalette.statusColor(for: tile.status) : .secondary)
                        .frame(width: 56, height: 18)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(value.primary)
                            .font(Instrument.Typography.titleNumeric)
                            .foregroundStyle(PageStyle.valueColor(for: tile.status))
                        if let secondary = value.secondary {
                            Text(secondary)
                                .font(Instrument.Typography.micro)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 76, alignment: .trailing)
                }
                .frame(height: 46)
            }
            .background(
                RoundedRectangle(cornerRadius: Instrument.Radius.chip)
                    .fill(Color.primary.opacity(isHovered ? 0.05 : 0))
                    .padding(.horizontal, -Instrument.Space.s)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [tile.displayName, value.primary, value.secondary, context].compactMap { $0 }.joined(separator: ", ")
        )
        .accessibilityAddTraits(.isButton)
    }
}

/// Hairline trend with no axes; the scale is the series' own range with a floor of zero.
struct Sparkline: View {
    let values: [Double]
    var color: Color = .secondary

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let top = max(values.max() ?? 1, 0.0001)
            var path = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(
                    x: size.width * CGFloat(index) / CGFloat(values.count - 1),
                    y: size.height - 1 - (size.height - 2) * CGFloat(min(1, max(0, value / top)))
                )
                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
