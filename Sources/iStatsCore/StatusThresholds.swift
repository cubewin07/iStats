import Foundation

/// Semantic status severity level strictly adhering to the 4 universal status colors.
public enum StatusLevel: String, Codable, CaseIterable, Sendable, Comparable {
    case fine       // Normal, quiet, nominal headroom
    case elevated   // Warm, busy, spinning up, noticeable usage
    case warning    // High, loud, under pressure, warning threshold reached
    case critical   // Maxed out, overheating, emergency throttling

    public var isQuiet: Bool {
        self == .fine
    }

    public var severityRank: Int {
        switch self {
        case .fine: return 0
        case .elevated: return 1
        case .warning: return 2
        case .critical: return 3
        }
    }

    public var symbolName: String {
        switch self {
        case .fine: return "checkmark.circle"
        case .elevated: return "info.circle"
        case .warning: return "exclamationmark.triangle"
        case .critical: return "exclamationmark.octagon"
        }
    }

    public static func < (lhs: StatusLevel, rhs: StatusLevel) -> Bool {
        lhs.severityRank < rhs.severityRank
    }
}

/// How hot the Mac is, and which part is to blame.
public struct ThermalAssessment: Sendable, Equatable {
    public struct Part: Sendable, Equatable {
        public let source: MetricSource
        public let celsius: Double

        public init(source: MetricSource, celsius: Double) {
            self.source = source
            self.celsius = celsius
        }
    }

    public let level: StatusLevel
    /// Set only when one part is in a worse state than macOS's own thermal pressure.
    public let hotPart: Part?

    public init(level: StatusLevel, hotPart: Part?) {
        self.level = level
        self.hotPart = hotPart
    }
}

/// Canonical, pure severity evaluation tables for all metric categories.
public enum StatusThresholds {
    /// Evaluates total CPU usage percentage.
    public static func cpu(usagePercent: Double) -> StatusLevel {
        if usagePercent >= 90.0 {
            return .critical
        } else if usagePercent >= 65.0 {
            return .warning
        } else if usagePercent >= 25.0 {
            return .elevated
        } else {
            return .fine
        }
    }

    /// Memory health is the kernel's own pressure level. Swap in use at normal pressure is
    /// ordinary: macOS parks idle memory there for days.
    public static func memory(pressure: MemoryPressure) -> StatusLevel {
        switch pressure {
        case .critical: return .critical
        case .warning: return .warning
        case .normal: return .fine
        }
    }

    /// Evaluates memory health based on a MemorySample.
    public static func memory(sample: MemorySample) -> StatusLevel {
        memory(pressure: sample.pressure)
    }

    /// Evaluates GPU utilization percentage.
    public static func gpu(utilizationPercent: Double) -> StatusLevel {
        if utilizationPercent >= 92.0 {
            return .critical
        } else if utilizationPercent >= 75.0 {
            return .warning
        } else if utilizationPercent >= 50.0 {
            return .elevated
        } else {
            return .fine
        }
    }

    /// Evaluates thermal pressure directly to a status severity level.
    public static func thermalPressure(_ pressure: ThermalPressure) -> StatusLevel {
        switch pressure {
        case .critical:
            return .critical
        case .serious:
            return .warning
        case .fair:
            return .elevated
        case .nominal:
            return .fine
        }
    }

    /// Evaluates component temperature against source-specific thresholds and system thermal pressure.
    public static func temperature(
        celsius: Double,
        source: MetricSource = .peak,
        pressure: ThermalPressure? = nil
    ) -> StatusLevel {
        // OS thermal pressure overrides if more severe
        let pressureLevel: StatusLevel = pressure.map(thermalPressure) ?? .fine

        let tempLevel: StatusLevel
        switch source {
        case .cpu, .gpu, .peak:
            if celsius >= 90.0 {
                tempLevel = .critical
            } else if celsius >= 75.0 {
                tempLevel = .warning
            } else if celsius >= 60.0 {
                tempLevel = .elevated
            } else {
                tempLevel = .fine
            }
        case .memory:
            if celsius >= 75.0 {
                tempLevel = .critical
            } else if celsius >= 60.0 {
                tempLevel = .warning
            } else if celsius >= 50.0 {
                tempLevel = .elevated
            } else {
                tempLevel = .fine
            }
        case .ssd:
            if celsius >= 70.0 {
                tempLevel = .critical
            } else if celsius >= 55.0 {
                tempLevel = .warning
            } else if celsius >= 45.0 {
                tempLevel = .elevated
            } else {
                tempLevel = .fine
            }
        case .battery:
            if celsius >= 45.0 {
                tempLevel = .critical
            } else if celsius >= 38.0 {
                tempLevel = .warning
            } else if celsius >= 32.0 {
                tempLevel = .elevated
            } else {
                tempLevel = .fine
            }
        }

        return max(tempLevel, pressureLevel)
    }

    /// Evaluates fan speed as a fraction of physical operational range.
    public static func fan(rpm: Double, minRPM: Double, maxRPM: Double) -> StatusLevel {
        guard maxRPM > minRPM else { return .fine }
        let fraction = max(0.0, min(1.0, (rpm - minRPM) / (maxRPM - minRPM)))
        if fraction >= 0.95 {
            return .critical
        } else if fraction >= 0.80 {
            return .warning
        } else if fraction >= 0.50 {
            return .elevated
        } else {
            return .fine
        }
    }

    /// Evaluates volume disk capacity used percentage.
    public static func disk(usedPercent: Double) -> StatusLevel {
        if usedPercent >= 95.0 {
            return .critical
        } else if usedPercent >= 90.0 {
            return .warning
        } else if usedPercent >= 85.0 {
            return .elevated
        } else {
            return .fine
        }
    }

    /// Evaluates battery state, charge percentage, and power deficit.
    public static func battery(
        chargePercent: Double,
        isCharging: Bool,
        powerDeficitWatts: Double? = nil
    ) -> StatusLevel {
        if let deficit = powerDeficitWatts, deficit > 0 {
            return .warning
        }

        if !isCharging {
            if chargePercent <= 10.0 {
                return .critical
            } else if chargePercent <= 20.0 {
                return .warning
            } else if chargePercent <= 40.0 {
                return .elevated
            }
        }
        return .fine
    }

    // MARK: - Panel-level tables
    // Panels previously carried these cutoffs inline. They differ from the menu bar tables above on purpose
    // (panels stay quiet below 75 %), so they live here with tests instead of in views.

    /// Per-core tile and panel usage: quiet below 75 %.
    public static func cpuCore(usagePercent: Double) -> StatusLevel {
        if usagePercent >= 90.0 { return .critical }
        if usagePercent >= 75.0 { return .elevated }
        return .fine
    }

    /// Load average versus core count: above 1x the cores is elevated, above 1.5x is a warning.
    public static func cpuLoad(oneMinute: Double, coreCount: Int) -> StatusLevel {
        guard coreCount > 0 else { return .fine }
        let cores = Double(coreCount)
        if oneMinute > cores * 1.5 { return .warning }
        if oneMinute > cores { return .elevated }
        return .fine
    }

    /// CPU panel status: usage first (critical, then elevated), then an overloaded run queue.
    public static func cpuPanel(usagePercent: Double, loadOneMinute: Double?, coreCount: Int) -> StatusLevel {
        let usage = cpuCore(usagePercent: usagePercent)
        if usage != .fine { return usage }
        if let load = loadOneMinute, cpuLoad(oneMinute: load, coreCount: coreCount) == .warning { return .warning }
        return .fine
    }

    /// GPU panel status: a GPU recovery is always a warning; otherwise utilization alone.
    public static func gpuPanel(utilizationPercent: Double, recoveryCount: Int = 0) -> StatusLevel {
        if recoveryCount > 0 { return .warning }
        if utilizationPercent >= 95.0 { return .critical }
        if utilizationPercent >= 80.0 { return .elevated }
        return .fine
    }

    /// GPU allocated memory over the recommended working set.
    public static func gpuMemory(allocatedRatio: Double) -> StatusLevel {
        if allocatedRatio > 0.90 { return .critical }
        if allocatedRatio > 0.75 { return .elevated }
        return .fine
    }

    /// Chart reference lines for the Temperature panel (Celsius).
    public static let temperatureChartWarningCelsius: Double = 85.0
    public static let temperatureChartCriticalCelsius: Double = 98.0

    /// One part's row on the Temperature panel. Chips use the chart's own lines, so the panel never warns
    /// below the line it draws. Memory, storage and the battery suffer at far lower temperatures, so they
    /// keep their own limits. Merely warm parts stay quiet.
    public static func temperaturePanelPart(celsius: Double, source: MetricSource) -> StatusLevel {
        switch source {
        case .cpu, .gpu, .peak:
            if celsius >= temperatureChartCriticalCelsius { return .critical }
            if celsius >= temperatureChartWarningCelsius { return .warning }
            return .fine
        case .memory, .ssd, .battery:
            let level = temperature(celsius: celsius, source: source)
            return level >= .warning ? level : .fine
        }
    }

    /// Temperature panel status: the worse of macOS's thermal pressure and the worst single part.
    /// Chip hot spots are left to macOS's thermal pressure.
    public static func temperaturePanel(sample: ThermalSample, hasBattery: Bool = true) -> ThermalAssessment {
        let judged = ThermalSample(
            sensors: sample.sensors.filter { !ThermalSensorClassifier.isHotSpot($0) },
            pressure: sample.pressure
        )
        var level = sample.pressure.map(thermalPressure) ?? .fine
        var hotPart: ThermalAssessment.Part?
        // `.peak` covers unnamed sensors. It goes last, so a named part wins a tie.
        let sources = MetricSource.allCases.filter { $0 != .peak && ($0 != .battery || hasBattery) } + [.peak]
        for source in sources {
            guard let celsius = ThermalSensorClassifier.peakCelsius(in: judged, for: source) else { continue }
            let partLevel = temperaturePanelPart(celsius: celsius, source: source)
            if partLevel > level {
                level = partLevel
                hotPart = ThermalAssessment.Part(source: source, celsius: celsius)
            }
        }
        return ThermalAssessment(level: level, hotPart: hotPart)
    }

    /// The busiest fan's status. Fans that do not report their limits cannot be judged and stay quiet.
    public static func fan(sample: FanSample) -> StatusLevel {
        sample.fans.reduce(.fine) { current, reading in
            guard let minRPM = reading.minRPM, let maxRPM = reading.maxRPM else { return current }
            return max(current, fan(rpm: Double(reading.rpm), minRPM: Double(minRPM), maxRPM: Double(maxRPM)))
        }
    }

}
