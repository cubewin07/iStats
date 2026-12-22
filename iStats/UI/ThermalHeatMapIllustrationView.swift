import SwiftUI
import iStatsCore

/// Live 4-zone Mac heat map silhouette illustration (CPU, GPU, RAM, SSD/Enclosure).
/// Maps temperatures to subsystem medians with a ~100 °C scale to prevent single hot sensor alarms.
public struct ThermalHeatMapIllustrationView: View {
    public let sample: ThermalSample?
    public let temperatureUnit: Units.TemperatureUnit
    public let size: CGSize
    public let showLabels: Bool

    public init(
        sample: ThermalSample?,
        temperatureUnit: Units.TemperatureUnit = .celsius,
        size: CGSize = CGSize(width: 144, height: 82),
        showLabels: Bool = true
    ) {
        self.sample = sample
        self.temperatureUnit = temperatureUnit
        self.size = size
        self.showLabels = showLabels
    }

    public var body: some View {
        ZStack {
            // Mac Unibody Silhouette Container
            RoundedRectangle(cornerRadius: 8)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(nsColor: .controlBackgroundColor).opacity(0.85),
                            Color(nsColor: .windowBackgroundColor).opacity(0.95)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.15), radius: 2.5, x: 0, y: 1)

            // 4 Heat Zones (2x2 Grid)
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    zoneTile(title: "CPU", temp: cpuPeakTemp)
                    zoneTile(title: "GPU", temp: gpuPeakTemp)
                }
                HStack(spacing: 4) {
                    zoneTile(title: "RAM", temp: ramPeakTemp)
                    zoneTile(title: "SSD", temp: ssdPeakTemp)
                }
            }
            .padding(5)
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: - Zone Calculation (hottest sensor, to match the lists beside it)

    private var cpuPeakTemp: Double? {
        hottest(.cpu, otherwise: ["Package", "SoC", "Core", "Cluster"])
    }

    private var gpuPeakTemp: Double? {
        hottest(.gpu)
    }

    private var ramPeakTemp: Double? {
        hottest(.memory, otherwise: ["Module"])
    }

    private var ssdPeakTemp: Double? {
        hottest(.storage, otherwise: ["Flash"])
    }

    /// Uses the same matching as the per-part popovers. The looser keywords only apply when that
    /// finds nothing, and never claim a GPU sensor ("GPU Core") for another zone.
    private func hottest(_ subsystem: ThermalSubsystem, otherwise keywords: [String] = []) -> Double? {
        guard let sample else { return nil }
        if let peak = subsystem.peak(in: sample) { return peak }
        return sample.sensors
            .filter { sensor in
                !ThermalSubsystem.gpu.matches(sensor: sensor)
                    && keywords.contains { sensor.name.localizedCaseInsensitiveContains($0) }
            }
            .map(\.celsius)
            .max()
    }

    // MARK: - Zone Tile

    private func zoneTile(title: String, temp: Double?) -> some View {
        let color = temp != nil ? zoneColor(for: temp!) : Color.secondary.opacity(0.4)

        return ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(
                    LinearGradient(
                        colors: [
                            color.opacity(temp != nil ? 0.22 : 0.08),
                            color.opacity(temp != nil ? 0.12 : 0.04)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(color.opacity(temp != nil ? 0.45 : 0.15), lineWidth: 0.75)
                )

            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: size.width > 100 ? 10 : 8.5, weight: .bold, design: .rounded))
                    .foregroundColor(.secondary)

                if showLabels {
                    if let t = temp {
                        Text(Units.formatTemperature(t, unit: temperatureUnit, fractionDigits: 0))
                            .font(.system(size: size.width > 100 ? 11 : 9, weight: .bold, design: .monospaced))
                            .foregroundColor(.primary)
                    } else {
                        Text("—")
                            .font(.system(size: size.width > 100 ? 11 : 9, weight: .bold, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func zoneColor(for celsius: Double) -> Color {
        if celsius >= 95.0 {
            return .red
        } else if celsius >= 80.0 {
            return .orange
        } else if celsius >= 65.0 {
            return .yellow
        } else {
            return .green
        }
    }
}
