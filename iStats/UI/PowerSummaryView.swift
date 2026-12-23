import SwiftUI
import iStatsCore

/// Power overview: charge or draw, where the power comes from, trend and battery health.
public struct PowerSummaryView: View {
    public let sample: PowerSample?
    public let history: [Sample<PowerSample>]
    public let refreshInterval: TimeInterval

    public init(
        sample: PowerSample? = nil,
        history: [Sample<PowerSample>] = [],
        refreshInterval: TimeInterval = 2.0
    ) {
        self.sample = sample
        self.history = history
        self.refreshInterval = refreshInterval
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PopoverMetrics.sectionSpacing) {
            if let sample = sample {
                VStack(alignment: .leading, spacing: 10) {
                    PowerHero(sample: sample) {
                        PowerBudgetIllustrationView(
                            sample: sample,
                            peakDraw: history.compactMap { $0.value.powerDrawWatts }.max() ?? 0,
                            size: CGSize(width: 52, height: 62)
                        )
                    }
                    PowerSupplyMeter(sample: sample)
                }
                .popoverCard()

                PowerTrendCard(history: history, interval: refreshInterval)

                if sample.hasBattery {
                    BatteryHealthTiles(sample: sample)
                    CollapsibleSection(title: "Battery details") {
                        BatteryDetailsCard(sample: sample)
                    }
                }
            } else {
                PopoverEmptyState(systemName: MetricCategory.power.popoverIconName, title: "Waiting for the first power reading")
            }
        }
    }
}

// MARK: - Shared Power Pieces

extension PowerSample {
    /// Current full charge as a share of the design capacity, capped at 100%.
    var healthPercent: Double? {
        guard let capacity = currentMaxCapacity, let design = designCapacity, capacity > 0, design > 0 else { return nil }
        return min(100, Double(capacity) / Double(design) * 100)
    }

    /// The adapter's rating, or `nil` when no adapter is reported.
    var supplyWatts: Double? {
        adapterWatts.flatMap { $0 > 0 ? $0 : nil }
    }

    /// Time to full or to empty, labelled for what it is. macOS needs a while after a change of
    /// power source before it has an estimate.
    var timeEstimate: (label: String, value: String)? {
        let time = timeRemaining.flatMap { $0 > 0 && $0 < 86_400 ? PopoverFormat.hoursMinutes($0) : nil }
        switch variant {
        case .charging: return ("Time to full", time ?? "Estimating…")
        case .discharging, .lowBattery, .powerDeficit: return ("Time left", time ?? "Estimating…")
        case .onHold, .charged, .acDesktop, .unavailable: return nil
        }
    }

    /// What the battery is doing, in a few words.
    var activityText: String {
        switch variant {
        case .charging: return "Charging"
        case .onHold: return "Plugged in, not charging"
        case .powerDeficit: return "Plugged in, but using the battery too"
        case .discharging: return "Running on battery"
        case .lowBattery: return "Low, plug in soon"
        case .charged: return "Fully charged"
        case .acDesktop: return "Plugged in"
        case .unavailable: return "Charge not reported"
        }
    }

    var chargeLevel: StatusLevel {
        guard let charge = charge, isUsingBatteryPower else { return .fine }
        if charge <= 10 { return .critical }
        if charge <= 20 { return .warning }
        return .fine
    }

    var chargeColor: Color {
        chargeLevel == .fine ? PopoverPalette.series3 : chargeLevel.fillColor
    }
}

/// Charge for Macs with a battery, power draw for those without.
struct PowerHero<Accessory: View>: View {
    let sample: PowerSample
    @ViewBuilder let accessory: () -> Accessory

    private var chargeDetail: String {
        guard let estimate = sample.timeEstimate else { return sample.activityText }
        return "\(sample.activityText). \(estimate.label): \(estimate.value)"
    }

    var body: some View {
        if sample.hasBattery {
            HeroReadout(label: "Battery", value: sample.charge.map(PopoverFormat.percent), detail: chargeDetail, accessory: accessory)
        } else {
            HeroReadout(
                label: "Power draw",
                value: sample.powerDrawWatts.map(PopoverFormat.watts),
                detail: "Plugged in, no battery",
                accessory: accessory
            )
        }
    }
}

/// How much of the adapter's rating the Mac is using.
struct PowerSupplyMeter: View {
    let sample: PowerSample

    var body: some View {
        if let draw = sample.powerDrawWatts, let supply = sample.supplyWatts {
            MeterRow(
                "Using",
                value: "\(PopoverFormat.watts(draw)) of \(String(format: "%.0f W", supply)) adapter",
                detail: draw > supply ? "The battery is making up the difference" : nil,
                fraction: draw / supply,
                color: draw > supply ? StatusLevel.warning.fillColor : PopoverPalette.series1
            )
        } else if sample.hasBattery {
            KeyValueRow("Power draw", value: sample.powerDrawWatts.map(PopoverFormat.watts))
        }
    }
}

struct PowerTrendCard: View {
    let history: [Sample<PowerSample>]
    let interval: TimeInterval
    var height: CGFloat = 56

    var body: some View {
        let series = [TrendSeries("Draw", points: history.trend { $0.powerDrawWatts }, color: PopoverPalette.series1)]
        if !(series.first?.points.isEmpty ?? true) {
            TrendCard(
                "Power draw",
                series: series,
                range: TrendCard.autoRange(series, floor: 20),
                interval: interval,
                height: height,
                format: PopoverFormat.watts
            )
        }
    }
}

struct BatteryHealthTiles: View {
    let sample: PowerSample

    var body: some View {
        StatTileRow {
            StatTile("Battery health", value: sample.healthPercent.map(PopoverFormat.percent), detail: sample.condition)
            StatTile(
                "Charge cycles",
                value: sample.cycleCount.map(String.init),
                detail: sample.designCycleCount.map { "Rated for \($0)" }
            )
        }
    }
}

struct BatteryDetailsCard: View {
    let sample: PowerSample

    private func capacity(_ value: Int?) -> String? {
        value.flatMap { $0 > 0 ? "\(NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal)) mAh" : nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            KeyValueRow("Full charge now", value: capacity(sample.currentMaxCapacity))
            KeyValueRow("Full charge when new", value: capacity(sample.designCapacity))
            KeyValueRow("Voltage", value: sample.voltageVolts.map { String(format: "%.2f V", $0) })
            if let current = sample.amperageMilliAmps {
                KeyValueRow("Current", value: String(format: "%+.0f mA", current))
            }
            if let adapter = sample.adapterName ?? sample.supplyWatts.map({ String(format: "%.0f W", $0) }) {
                KeyValueRow("Adapter", value: adapter)
            }
        }
        .popoverCard()
    }
}
