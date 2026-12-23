import SwiftUI
import iStatsCore

/// Temperature overview: hottest part, a map of the Mac, trend and every sensor.
public struct ThermalSummaryView: View {
    public let sample: ThermalSample?
    public let history: [Sample<ThermalSample>]
    public let temperatureUnit: Units.TemperatureUnit
    public let refreshInterval: TimeInterval

    public init(
        sample: ThermalSample? = nil,
        history: [Sample<ThermalSample>] = [],
        temperatureUnit: Units.TemperatureUnit = .celsius,
        refreshInterval: TimeInterval = 2.0
    ) {
        self.sample = sample
        self.history = history
        self.temperatureUnit = temperatureUnit
        self.refreshInterval = refreshInterval
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PopoverMetrics.sectionSpacing) {
            if let sample = sample, let hottest = sample.hottest {
                HStack(spacing: 12) {
                    ThermalHeatMapIllustrationView(
                        sample: sample,
                        temperatureUnit: temperatureUnit,
                        size: CGSize(width: 138, height: 86)
                    )
                    .accessibilityHidden(true)

                    HeroReadout(
                        label: "Hottest part",
                        value: Units.formatTemperature(hottest.celsius, unit: temperatureUnit, fractionDigits: 0),
                        detail: hottest.displayName
                    )
                }
                .popoverCard()

                ThermalTrendCard(
                    title: "Hottest sensor",
                    points: history.trend { $0.hottest?.celsius },
                    temperatureUnit: temperatureUnit,
                    interval: refreshInterval
                )

                if let pressure = sample.pressure {
                    ThermalPressureRow(pressure: pressure)
                        .popoverCard()
                }

                CollapsibleSection(title: "All sensors", count: sample.sensors.count) {
                    SensorList(sensors: sample.sensors, temperatureUnit: temperatureUnit)
                }
            } else {
                PopoverEmptyState(
                    systemName: MetricCategory.thermal.popoverIconName,
                    title: sample == nil ? "Waiting for the first temperature reading" : "No temperature sensors",
                    message: sample == nil ? nil : "This Mac did not report any temperature sensors."
                )
            }
        }
    }
}

// MARK: - Shared Thermal Pieces

extension SensorReading {
    /// Sensor name without the hardware boilerplate.
    var displayName: String {
        let cleaned = name
            .replacingOccurrences(of: "Thermal Sensor", with: "")
            .replacingOccurrences(of: "Die Temperature", with: "")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? name : cleaned
    }
}

extension ThermalSample {
    var hottest: SensorReading? {
        sensors.max { $0.celsius < $1.celsius }
    }
}

enum ThermalScale {
    /// A shared chart scale: room temperature to 100 °C, extended if a reading goes past it.
    static func range(for series: [TrendSeries]) -> ClosedRange<Double> {
        let values = series.flatMap(\.points).map(\.value)
        let low = min(20, (values.min() ?? 20) - 5)
        let high = max(100, (values.max() ?? 100) + 5)
        return low...high
    }
}

struct ThermalTrendCard: View {
    let title: String
    let points: [TrendPoint]
    let temperatureUnit: Units.TemperatureUnit
    let interval: TimeInterval
    var height: CGFloat = 56

    var body: some View {
        let series = [TrendSeries("Temperature", points: points, color: PopoverPalette.series1)]
        TrendCard(
            title,
            series: series,
            range: ThermalScale.range(for: series),
            interval: interval,
            height: height,
            format: { [temperatureUnit] in Units.formatTemperature($0, unit: temperatureUnit, fractionDigits: 0) }
        )
    }
}

/// Whether macOS is slowing the Mac down because of heat.
struct ThermalPressureRow: View {
    let pressure: ThermalPressure

    private var explanation: String {
        switch pressure {
        case .nominal: return "Running at full speed"
        case .fair: return "Warm, still at full speed"
        case .serious: return "Slowing down to cool"
        case .critical: return "Slowed down a lot to cool"
        }
    }

    var body: some View {
        KeyValueRow("macOS response to heat", value: explanation)
    }
}

/// Sensors hottest first, with a meter so outliers stand out. Long lists scroll.
struct SensorList: View {
    let sensors: [SensorReading]
    let temperatureUnit: Units.TemperatureUnit

    var body: some View {
        let sorted = sensors.sorted { $0.celsius > $1.celsius }
        BoundedList(count: sorted.count, rowHeight: 22) {
            VStack(spacing: 7) {
                ForEach(Array(sorted.enumerated()), id: \.offset) { _, sensor in
                    HStack(spacing: 8) {
                        Text(sensor.displayName)
                            .font(PopoverFont.row)
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        LevelMeter(fraction: sensor.celsius / 100, color: PopoverPalette.series1, height: 4)
                            .frame(width: 54)
                        Text(Units.formatTemperature(sensor.celsius, unit: temperatureUnit, fractionDigits: 0))
                            .font(PopoverFont.rowValue)
                            .foregroundColor(.primary)
                            .frame(width: 46, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .popoverCard()
    }
}
