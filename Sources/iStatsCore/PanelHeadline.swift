import Foundation

/// Pure headline copy generator for Instrument panel glance cards (ADR 0009 / Task 8.7).
/// Generates terse, numeric diagnostic copy for all 8 categories, omitting nil fields.
public enum PanelHeadline {

    // MARK: - CPU
    public static func cpu(sample: CPUSample?, clockSpeedHz: UInt64? = nil) -> String {
        guard let s = sample else { return "Processor telemetry unavailable" }
        var parts: [String] = []

        let usage = s.totalUsage
        if usage >= 85.0 {
            parts.append("Heavy load")
        } else if usage >= 50.0 {
            parts.append("Moderate load")
        } else if usage >= 15.0 {
            parts.append("Light load")
        } else {
            parts.append("Mostly idle")
        }

        let coreCount = s.perCore.count
        if coreCount > 0 {
            parts.append("\(coreCount) cores")
        }

        let hz = clockSpeedHz ?? s.frequencyHz
        if let hz = hz, hz > 0 {
            parts.append(Units.formatFrequencyHz(hz))
        }

        return parts.joined(separator: " · ")
    }

    // MARK: - Memory
    public static func memory(sample: MemorySample?, standard: Units.ByteUnitStandard = .si) -> String {
        guard let s = sample else { return "Memory telemetry unavailable" }
        var parts: [String] = []

        switch s.pressure {
        case .critical:
            parts.append("Pressure critical")
        case .warning:
            parts.append("Pressure elevated")
        case .normal:
            parts.append("Pressure normal")
        }

        if s.compressed > 0 {
            parts.append("\(Units.formatBytes(UInt64(s.compressed), standard: standard, fractionDigits: 1)) compressed")
        }

        if s.swapUsed > 0 {
            parts.append("\(Units.formatBytes(UInt64(s.swapUsed), standard: standard, fractionDigits: 1)) swap")
        }

        return parts.joined(separator: " · ")
    }

    // MARK: - GPU
    public static func gpu(sample: GPUSample?) -> String {
        guard let s = sample else { return "GPU telemetry unavailable" }
        var parts: [String] = []

        let util = s.utilization ?? 0.0
        if util >= 80.0 {
            parts.append("Heavy GPU load")
        } else if util >= 25.0 {
            parts.append("Active")
        } else {
            parts.append("Idle")
        }

        parts.append(String(format: "%.0f%% utilization", util))

        if let temp = s.tempCelsius, temp > 0 {
            parts.append(String(format: "%.0f°C", temp))
        }

        return parts.joined(separator: " · ")
    }

    // MARK: - Thermal
    /// `status` is the panel's own status, so the words never say "nominal" beside a warning.
    public static func thermal(
        sample: ThermalSample?,
        cpuTemp: Double? = nil,
        gpuTemp: Double? = nil,
        unit: Units.TemperatureUnit = .celsius,
        status: StatusLevel = .fine
    ) -> String {
        guard let s = sample else { return "Thermal telemetry unavailable" }
        if s.sensors.isEmpty, s.pressure == nil { return "No temperature readings" }
        var parts: [String] = []

        switch max(status, s.pressure.map(StatusThresholds.thermalPressure) ?? .fine) {
        case .critical: parts.append("Critical heat")
        case .warning: parts.append("High heat")
        case .elevated: parts.append("Warm")
        case .fine: parts.append("Nominal temperature")
        }

        var sensorTemps: [String] = []
        if let cpu = cpuTemp, cpu > 0 {
            let displayCpu = (unit == .fahrenheit) ? Units.celsiusToFahrenheit(cpu) : cpu
            sensorTemps.append("CPU \(Int(round(displayCpu)))°")
        }
        if let gpu = gpuTemp, gpu > 0 {
            let displayGpu = (unit == .fahrenheit) ? Units.celsiusToFahrenheit(gpu) : gpu
            sensorTemps.append("GPU \(Int(round(displayGpu)))°")
        }

        if !sensorTemps.isEmpty {
            parts.append(sensorTemps.joined(separator: ", "))
        }

        return parts.joined(separator: " · ")
    }

    // MARK: - Fan
    public static func fan(sample: FanSample?) -> String {
        guard let s = sample else { return "Fan telemetry unavailable" }
        if s.fans.isEmpty {
            return "Fanless passive cooling"
        }

        var parts: [String] = []
        let fastest = s.fans.max { $0.rpm < $1.rpm }
        let maxRpm = fastest?.rpm ?? 0

        if maxRpm <= 0 {
            parts.append("Stopped")
        } else if let fan = fastest, let low = fan.minRPM, let high = fan.maxRPM, high > low {
            // Loud means close to this fan's own limit: 4,000 RPM is half speed for some fans and full for others.
            let level = StatusThresholds.fan(rpm: Double(fan.rpm), minRPM: Double(low), maxRPM: Double(high))
            let isQuiet = FanMath.fraction(rpm: fan.rpm, min: low, max: high) < 0.25
            parts.append(level >= .warning ? "High speed" : (isQuiet ? "Quiet" : "Spinning"))
        } else if maxRpm > 4000 {
            parts.append("High speed")
        } else if maxRpm > 2000 {
            parts.append("Spinning")
        } else {
            parts.append("Quiet")
        }

        // The hero is the fastest fan's speed, so it is not repeated here.
        parts.append(s.fans.count == 1 ? "1 fan" : "fastest of \(s.fans.count) fans")

        return parts.joined(separator: " · ")
    }

    // MARK: - Network
    /// State and link. The speeds are the hero and the address has its own row.
    /// `interface` limits the text to one interface; without it, all of them count.
    public static func network(sample: NetworkSample?, interface: InterfaceThroughput? = nil) -> String {
        guard let s = sample else { return "Network telemetry unavailable" }
        if s.connectionHealth?.status == .disconnected { return "Offline" }
        let total = interface.map { $0.bytesInPerSec + $0.bytesOutPerSec } ?? (s.totalBytesInPerSec + s.totalBytesOutPerSec)
        let state = total > 500_000 ? "Active" : "Idle"
        return [state, (interface?.type ?? s.primaryType)?.displayName].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Disk
    public static func disk(sample: DiskSample?, freeBytes: Int64? = nil, standard: Units.ByteUnitStandard = .si) -> String {
        guard let s = sample else { return "Disk telemetry unavailable" }
        var parts: [String] = []

        let read = s.io?.bytesReadPerSec ?? 0.0
        let write = s.io?.bytesWrittenPerSec ?? 0.0
        let totalRate = read + write

        if totalRate > 5_000_000 { // > 5 MB/s
            parts.append("Active")
            parts.append("\(Units.formatBytes(UInt64(max(0, totalRate)), standard: standard, fractionDigits: 1))/s")
        } else {
            parts.append("Idle")
        }

        let free = freeBytes ?? s.volumes.first.map { Int64($0.free) }
        if let free = free, free > 0 {
            parts.append("\(Units.formatBytes(UInt64(free), standard: standard, fractionDigits: 1)) free")
        }

        return parts.joined(separator: " · ")
    }
}
