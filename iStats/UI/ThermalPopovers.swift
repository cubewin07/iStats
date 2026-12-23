import SwiftUI
import iStatsCore

// MARK: - Subsystems

/// A group of temperature sensors with limits that suit that kind of hardware.
public enum ThermalSubsystem: String, CaseIterable, Identifiable, Sendable {
    case cpu
    case gpu
    case memory
    case storage
    case battery

    public var id: String { rawValue }

    /// Name used in sentences.
    public var name: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "Memory"
        case .storage: return "SSD"
        case .battery: return "Battery"
        }
    }

    public var title: String { "\(name) Temperature" }

    public var icon: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu: return "square.grid.2x2"
        case .memory: return "memorychip"
        case .storage: return "internaldrive"
        case .battery: return "battery.100.bolt"
        }
    }

    /// Celsius at which this hardware counts as warm, and as hot. Batteries age from heat far
    /// below temperatures that are routine for a CPU.
    public var limits: (warm: Double, hot: Double) {
        switch self {
        case .cpu: return (75, 90)
        case .gpu: return (70, 85)
        case .memory: return (70, 85)
        case .storage: return (55, 70)
        case .battery: return (35, 45)
        }
    }

    public func matches(sensor: SensorReading) -> Bool {
        switch self {
        case .cpu:
            return sensor.name.contains("CPU") || sensor.name.contains("Efficiency Core")
        case .gpu:
            return sensor.name.contains("GPU")
        case .memory:
            return sensor.name.contains("Memory") || sensor.name.contains("RAM")
        case .storage:
            return sensor.name.contains("Storage") || sensor.name.contains("NAND") || sensor.name.contains("SSD")
        case .battery:
            return sensor.name.contains("Battery")
        }
    }

    public func sensors(in sample: ThermalSample) -> [SensorReading] {
        sample.sensors.filter(matches(sensor:))
    }

    public func peak(in sample: ThermalSample) -> Double? {
        sensors(in: sample).map(\.celsius).max()
    }

    /// Judges the hottest matching sensor against this hardware's own limits.
    public func verdict(for sample: ThermalSample, unit: Units.TemperatureUnit = .celsius) -> MetricVerdict {
        guard let peak = peak(in: sample) else {
            return MetricVerdict(
                level: .fine,
                badgeText: "No sensor",
                dadSentence: "This Mac does not report a \(name) temperature",
                primaryValue: "—"
            )
        }
        let value = Units.formatTemperature(peak, unit: unit, fractionDigits: 0)
        if peak >= limits.hot {
            return MetricVerdict(
                level: .critical,
                badgeText: "Hot",
                dadSentence: self == .battery
                    ? "Hot enough to age the battery. Unplug or cool the Mac."
                    : "\(name) is hotter than it should stay for long",
                primaryValue: value
            )
        }
        if peak >= limits.warm {
            return MetricVerdict(
                level: .warning,
                badgeText: "Warm",
                dadSentence: self == .battery
                    ? "Warmer than ideal for battery life"
                    : "\(name) is warm, which is normal under load",
                primaryValue: value
            )
        }
        return MetricVerdict(
            level: .fine,
            badgeText: "Normal",
            dadSentence: "\(name) temperature is normal",
            primaryValue: value
        )
    }
}

// MARK: - Overview

struct ThermalPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    var sample: ThermalSample?

    var body: some View {
        LivePopover(
            .thermal, coordinator: coordinator, preferences: preferences, sample: sample,
            verdict: { VerdictEvaluator.evaluateThermal($0.sample, unit: $0.temperatureUnit) }
        ) { reading in
            ThermalSummaryView(
                sample: reading.sample,
                history: reading.history,
                temperatureUnit: reading.temperatureUnit,
                refreshInterval: reading.interval
            )
        }
    }
}

// MARK: - One Subsystem

/// CPU, GPU, memory, SSD or battery temperature, judged by limits that fit that part.
struct ThermalSubsystemPopoverView: View {
    let subsystem: ThermalSubsystem
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .thermal, title: subsystem.title, coordinator: coordinator, preferences: preferences,
            verdict: { [subsystem] in subsystem.verdict(for: $0.sample, unit: $0.temperatureUnit) }
        ) { reading in
            let sensors = subsystem.sensors(in: reading.sample)

            if let peak = subsystem.peak(in: reading.sample) {
                hero(peak: peak, sensors: sensors, reading: reading)

                ThermalTrendCard(
                    title: "\(subsystem.name) temperature",
                    points: reading.history.trend { subsystem.peak(in: $0) },
                    temperatureUnit: reading.temperatureUnit,
                    interval: reading.interval
                )

                if sensors.count > 1 {
                    VStack(alignment: .leading, spacing: 6) {
                        PopoverSectionHeader("Sensors", trailing: "\(sensors.count)")
                        SensorList(sensors: sensors, temperatureUnit: reading.temperatureUnit)
                    }
                }
            } else {
                PopoverEmptyState(
                    systemName: subsystem.icon,
                    title: "No \(subsystem.name) sensor",
                    message: "macOS does not expose this temperature on every Mac. Other temperatures may still be available."
                )
            }
        }
    }

    private func hero(peak: Double, sensors: [SensorReading], reading: LiveReading<ThermalSample>) -> some View {
        let average = sensors.reduce(0.0) { $0 + $1.celsius } / Double(sensors.count)
        let format = { (celsius: Double) in
            Units.formatTemperature(celsius, unit: reading.temperatureUnit, fractionDigits: 0)
        }
        // The scale runs past the hot limit so the marker is never at the very end.
        let scaleTop = subsystem.limits.hot * 1.2
        return VStack(alignment: .leading, spacing: 8) {
            HeroReadout(
                label: sensors.count > 1 ? "Hottest sensor" : "Temperature",
                value: Units.formatTemperature(peak, unit: reading.temperatureUnit, fractionDigits: 1),
                detail: sensors.count > 1 ? "Average \(format(average)) across \(sensors.count) sensors" : nil
            ) {
                SymbolTile(systemName: subsystem.icon, tint: MetricCategory.thermal.accentColor)
            }
            LevelMeter(
                fraction: peak / scaleTop,
                color: subsystem.verdict(for: reading.sample).level.fillColor,
                height: 8,
                markers: [subsystem.limits.warm / scaleTop, subsystem.limits.hot / scaleTop]
            )
            Text("Warm from \(format(subsystem.limits.warm)), hot from \(format(subsystem.limits.hot))")
                .font(PopoverFont.caption)
                .foregroundColor(.secondary)
        }
        .popoverCard()
    }
}

struct ThermalCPUPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        ThermalSubsystemPopoverView(subsystem: .cpu, coordinator: coordinator, preferences: preferences)
    }
}

struct ThermalGPUPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        ThermalSubsystemPopoverView(subsystem: .gpu, coordinator: coordinator, preferences: preferences)
    }
}

struct ThermalMemoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        ThermalSubsystemPopoverView(subsystem: .memory, coordinator: coordinator, preferences: preferences)
    }
}

struct ThermalStoragePopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        ThermalSubsystemPopoverView(subsystem: .storage, coordinator: coordinator, preferences: preferences)
    }
}

struct ThermalBatteryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        ThermalSubsystemPopoverView(subsystem: .battery, coordinator: coordinator, preferences: preferences)
    }
}

// MARK: - Ring

/// The hottest reading on a ring, with each part of the Mac beside it.
struct ThermalRingPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .thermal, title: "Temperature Ring", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateThermal($0.sample, unit: $0.temperatureUnit) }
        ) { reading in
            let hottest = reading.sample.hottest

            HStack(spacing: 16) {
                RingGauge(
                    fraction: hottest.map { $0.celsius / 100 },
                    color: VerdictEvaluator.evaluateThermal(reading.sample).level.fillColor
                ) {
                    RingCaption(
                        value: hottest.map { Units.formatTemperature($0.celsius, unit: reading.temperatureUnit, fractionDigits: 0) },
                        caption: "hottest"
                    )
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Hottest sensor")
                .accessibilityValue(
                    hottest.map {
                        "\($0.displayName), \(Units.formatTemperature($0.celsius, unit: reading.temperatureUnit, fractionDigits: 0))"
                    } ?? "Not reported"
                )

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(ThermalSubsystem.allCases) { subsystem in
                        if let peak = subsystem.peak(in: reading.sample) {
                            KeyValueRow(
                                subsystem.name,
                                value: Units.formatTemperature(peak, unit: reading.temperatureUnit, fractionDigits: 0)
                            )
                        }
                    }
                }
            }
            .popoverCard()

            ThermalTrendCard(
                title: "Hottest sensor",
                points: reading.history.trend { $0.hottest?.celsius },
                temperatureUnit: reading.temperatureUnit,
                interval: reading.interval
            )

            if let pressure = reading.sample.pressure {
                ThermalPressureRow(pressure: pressure)
                    .popoverCard()
            }
        }
    }
}

// MARK: - History

/// Where temperature is heading, not just where it is.
struct ThermalHistoryPopoverView: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        LivePopover(
            .thermal, title: "Temperature History", coordinator: coordinator, preferences: preferences,
            verdict: { VerdictEvaluator.evaluateThermal($0.sample, unit: $0.temperatureUnit) }
        ) { reading in
            let points = reading.history.trend { $0.hottest?.celsius }

            HistoryStatTiles(
                points: points,
                current: reading.sample.hottest?.celsius,
                format: { [unit = reading.temperatureUnit] in
                    Units.formatTemperature($0, unit: unit, fractionDigits: 0)
                }
            )

            ThermalTrendCard(
                title: "Hottest sensor",
                points: points,
                temperatureUnit: reading.temperatureUnit,
                interval: reading.interval,
                height: 96
            )

            ThermalDirectionRow(points: points, temperatureUnit: reading.temperatureUnit)
                .popoverCard()
        }
    }
}

/// Heating, cooling or steady, with the rate of change.
private struct ThermalDirectionRow: View {
    let points: [TrendPoint]
    let temperatureUnit: Units.TemperatureUnit

    var body: some View {
        if let rate = TrendMath.changePerMinute(points) {
            let scaled = temperatureUnit == .fahrenheit ? rate * 9 / 5 : rate
            let isSteady = abs(rate) < 1
            HStack(spacing: 8) {
                Image(systemName: isSteady ? "arrow.right" : (rate > 0 ? "arrow.up.right" : "arrow.down.right"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
                KeyValueRow(
                    isSteady ? "Holding steady" : (rate > 0 ? "Heating up" : "Cooling down"),
                    value: isSteady ? "Under 1° change per minute" : String(format: "%+.1f%@ per minute", scaled, temperatureUnit.symbol)
                )
            }
        } else {
            KeyValueRow("Direction", value: "Collecting…")
        }
    }
}
