import SwiftUI
import iStatsCore

/// Shell shared by the fan popovers: they only differ once there is a fan to show.
private struct FanPopover<Content: View>: View {
    var title: String?
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    @ViewBuilder let content: (LiveReading<FanSample>, FanReading) -> Content

    var body: some View {
        LivePopover(
            .fan, title: title, coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateFan($0.sample) }
        ) { reading in
            if let fastest = reading.sample.fastest {
                content(reading, fastest)
            } else {
                FanlessCard()
            }
        }
    }
}

// MARK: - Overview

struct FanPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    var sample: FanSample?

    var body: some View {
        LivePopover(
            .fan, coordinator: coordinator, preferences: preferences, sample: sample,
            verdict: { VerdictEvaluator.evaluateFan($0.sample) }
        ) { reading in
            FanSummaryView(sample: reading.sample, history: reading.history, refreshInterval: reading.interval)
        }
    }
}

// MARK: - Dual RPM

/// Every fan's speed at a glance, side by side.
struct FanDualRPMPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        FanPopover(title: "Fan Speeds", coordinator: coordinator, preferences: preferences) { reading, _ in
            FanGrid(fans: reading.sample.fans) { fan in
                StatTile(
                    fan.name,
                    value: Units.formatRPM(fan.rpm),
                    detail: fan.effortText.map { "\($0) effort" } ?? "Maximum not reported",
                    fraction: fan.effort
                )
            }
            FanTrendCard(sample: reading.sample, history: reading.history, interval: reading.interval, height: 72)
        }
    }
}

/// Two items per row; a single fan takes the full width.
private struct FanGrid<Item: View>: View {
    let fans: [FanReading]
    @ViewBuilder let item: (FanReading) -> Item

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(max(fans.count, 1), 2)),
            spacing: 8
        ) {
            ForEach(Array(fans.enumerated()), id: \.offset) { _, fan in
                item(fan)
            }
        }
    }
}

// MARK: - Tachometer

struct FanTachometerPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        FanPopover(title: "Fan Tachometers", coordinator: coordinator, preferences: preferences) { reading, _ in
            FanGrid(fans: reading.sample.fans) { fan in
                VStack(spacing: 4) {
                    RingGauge(fraction: fan.effort, color: PopoverPalette.series1, size: 92, lineWidth: 9) {
                        RingCaption(value: "\(fan.rpm)", caption: "RPM")
                    }
                    Text(fan.name)
                        .font(PopoverFont.section)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(fan.effortText.map { "\($0) effort" } ?? "Maximum not reported")
                        .font(PopoverFont.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .popoverCard()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(fan.name)
                .accessibilityValue(Units.formatRPM(fan.rpm))
            }
            FanControlRow()
        }
    }
}

// MARK: - Blades

/// The spinning fan, large, with its speed.
struct FanBladesPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        FanPopover(title: "Fan Blades", coordinator: coordinator, preferences: preferences) { reading, fastest in
            FanHero(sample: reading.sample, fastest: fastest, illustrationSize: 104)
                .popoverCard()
            FanMeterList(sample: reading.sample)
            FanControlRow()
        }
    }
}

// MARK: - Speed Bars

struct FanBarsPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        FanPopover(title: "Fan Speed Range", coordinator: coordinator, preferences: preferences) { reading, _ in
            FanMeterList(sample: reading.sample)
            Text("Each bar runs from that fan's slowest to its fastest speed.")
                .font(PopoverFont.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            FanTrendCard(sample: reading.sample, history: reading.history, interval: reading.interval)
        }
    }
}

// MARK: - History

struct FanHistoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        FanPopover(title: "Fan History", coordinator: coordinator, preferences: preferences) { reading, fastest in
            HistoryStatTiles(
                points: reading.history.trend { $0.fastest.map { Double($0.rpm) } },
                current: Double(fastest.rpm),
                format: { Units.formatRPM(Int($0)) }
            )
            FanTrendCard(sample: reading.sample, history: reading.history, interval: reading.interval, height: 96)
            FanControlRow()
        }
    }
}
