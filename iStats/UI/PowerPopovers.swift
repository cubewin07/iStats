import SwiftUI
import iStatsCore

private func powerVerdict(_ reading: LiveReading<PowerSample>) -> MetricVerdict {
    VerdictEvaluator.evaluatePower(reading.sample)
}

/// Shown by the charge popovers on Macs without a battery.
private struct NoBatteryView: View {
    let sample: PowerSample

    var body: some View {
        PopoverEmptyState(
            systemName: "powerplug.fill",
            title: "This Mac has no battery",
            message: "It always runs from the wall, so there is no charge to show."
        )
        if let draw = sample.powerDrawWatts {
            KeyValueRow("Power draw", value: PopoverFormat.watts(draw))
                .popoverCard()
        }
    }
}

// MARK: - Overview

struct PowerPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    var sample: PowerSample?

    var body: some View {
        LivePopover(
            .power, coordinator: coordinator, preferences: preferences, sample: sample,
            verdict: powerVerdict
        ) { reading in
            PowerSummaryView(sample: reading.sample, history: reading.history, refreshInterval: reading.interval)
        }
    }
}

// MARK: - Draw & Adapter

/// What the Mac uses against what the adapter can supply.
struct PowerWattagePopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .power, title: "Power Draw & Adapter", coordinator: coordinator, preferences: preferences,
            verdict: powerVerdict
        ) { reading in
            StatTileRow {
                StatTile("Power draw", value: reading.sample.powerDrawWatts.map(PopoverFormat.watts), detail: "Right now")
                StatTile(
                    "Adapter",
                    value: reading.sample.supplyWatts.map { String(format: "%.0f W", $0) }
                        ?? (reading.sample.isUsingBatteryPower ? "None" : nil),
                    detail: reading.sample.isUsingBatteryPower ? "On battery" : "Rated maximum"
                )
            }

            if reading.sample.powerDrawWatts != nil && reading.sample.supplyWatts != nil {
                PowerSupplyMeter(sample: reading.sample)
                    .popoverCard()
            }

            PowerTrendCard(history: reading.history, interval: reading.interval, height: 72)

            if reading.sample.hasBattery {
                KeyValueRow("Battery", value: reading.sample.charge.map(PopoverFormat.percent))
                    .popoverCard()
            }
        }
    }
}

// MARK: - Charge Ring

struct PowerChargeRingPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .power, title: "Battery Charge", coordinator: coordinator, preferences: preferences,
            verdict: powerVerdict
        ) { reading in
            if reading.sample.hasBattery {
                HStack(spacing: 16) {
                    RingGauge(
                        fraction: reading.sample.charge.map { $0 / 100 },
                        color: reading.sample.chargeColor
                    ) {
                        RingCaption(value: reading.sample.charge.map(PopoverFormat.percent), caption: "charge")
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Battery charge")
                    .accessibilityValue(reading.sample.charge.map(PopoverFormat.percent) ?? "Not reported")

                    VStack(alignment: .leading, spacing: 8) {
                        Text(reading.sample.activityText)
                            .font(PopoverFont.title)
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let estimate = reading.sample.timeEstimate {
                            KeyValueRow(estimate.label, value: estimate.value)
                        }
                        KeyValueRow("Draw", value: reading.sample.powerDrawWatts.map(PopoverFormat.watts))
                        if let supply = reading.sample.supplyWatts {
                            KeyValueRow("Adapter", value: String(format: "%.0f W", supply))
                        }
                    }
                }
                .popoverCard()

                BatteryHealthTiles(sample: reading.sample)
            } else {
                NoBatteryView(sample: reading.sample)
            }
        }
    }
}

// MARK: - Charge Bar

/// Charge on a bar with the 20% and 80% points that matter for battery life.
struct PowerBarPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .power, title: "Charge Level", coordinator: coordinator, preferences: preferences,
            verdict: powerVerdict
        ) { reading in
            if reading.sample.hasBattery {
                VStack(alignment: .leading, spacing: 8) {
                    HeroReadout(
                        label: "Battery",
                        value: reading.sample.charge.map(PopoverFormat.percent),
                        detail: reading.sample.activityText
                    )
                    LevelMeter(
                        fraction: reading.sample.charge.map { $0 / 100 },
                        color: reading.sample.chargeColor,
                        height: 14,
                        markers: [0.2, 0.8]
                    )
                    Text("Marks at 20% and 80%. Staying between them is easiest on the battery.")
                        .font(PopoverFont.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let estimate = reading.sample.timeEstimate {
                        Divider()
                        KeyValueRow(estimate.label, value: estimate.value)
                    }
                }
                .popoverCard()

                BatteryHealthTiles(sample: reading.sample)
            } else {
                NoBatteryView(sample: reading.sample)
            }
        }
    }
}

// MARK: - Power Budget

/// Where power comes from and where it goes, with battery health.
struct PowerBudgetIllustrationPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .power, title: "Power Budget", coordinator: coordinator, preferences: preferences,
            verdict: powerVerdict
        ) { reading in
            VStack(alignment: .leading, spacing: 10) {
                PowerHero(sample: reading.sample) {
                    PowerBudgetIllustrationView(
                        sample: reading.sample,
                        peakDraw: reading.history.compactMap { $0.value.powerDrawWatts }.max() ?? 0,
                        size: CGSize(width: 84, height: 84)
                    )
                }
                PowerSupplyMeter(sample: reading.sample)
            }
            .popoverCard()

            if reading.sample.hasBattery {
                BatteryHealthTiles(sample: reading.sample)
                BatteryDetailsCard(sample: reading.sample)
            }
        }
    }
}

// MARK: - History

struct PowerHistoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .power, title: "Power History", coordinator: coordinator, preferences: preferences,
            verdict: powerVerdict
        ) { reading in
            let points = reading.history.trend { $0.powerDrawWatts }

            if points.isEmpty && reading.sample.powerDrawWatts == nil {
                PopoverEmptyState(
                    systemName: MetricCategory.power.popoverIconName,
                    title: "Power draw not reported",
                    message: "This Mac does not expose how many watts it is using."
                )
            } else {
                HistoryStatTiles(points: points, current: reading.sample.powerDrawWatts, format: PopoverFormat.watts)
                PowerTrendCard(history: reading.history, interval: reading.interval, height: 96)
            }

            if reading.sample.hasBattery {
                VStack(alignment: .leading, spacing: 8) {
                    KeyValueRow("Battery", value: reading.sample.charge.map(PopoverFormat.percent))
                    if let estimate = reading.sample.timeEstimate {
                        KeyValueRow(estimate.label, value: estimate.value)
                    }
                }
                .popoverCard()
            }
        }
    }
}
