import Foundation

/// Pure unit-conversion helpers (Requirement 11.3). No OS dependency.
public enum Units {

    // MARK: Temperature

    public static func celsiusToFahrenheit(_ c: Double) -> Double {
        c * 9.0 / 5.0 + 32.0
    }

    public static func fahrenheitToCelsius(_ f: Double) -> Double {
        (f - 32.0) * 5.0 / 9.0
    }

    /// Temperature display unit.
    public enum TemperatureUnit: String, CaseIterable, Identifiable, Codable, Sendable {
        case celsius = "celsius"
        case fahrenheit = "fahrenheit"

        public var id: String { rawValue }

        public var symbol: String {
            switch self {
            case .celsius: return "°C"
            case .fahrenheit: return "°F"
            }
        }

        public var displayName: String {
            switch self {
            case .celsius: return "Celsius (°C)"
            case .fahrenheit: return "Fahrenheit (°F)"
            }
        }
    }

    /// Format a temperature in Celsius to a formatted string based on the chosen unit (°C vs °F) (Requirement 11.3).
    public static func formatTemperature(
        _ celsius: Double,
        unit: TemperatureUnit = .celsius,
        fractionDigits: Int = 1
    ) -> String {
        guard celsius.isFinite && !celsius.isNaN else {
            return "N/A"
        }
        let value = unit == .fahrenheit ? celsiusToFahrenheit(celsius) : celsius
        return String(format: "%.\(fractionDigits)f %@", value, unit.symbol)
    }

    /// Format a SensorReading using the specified TemperatureUnit (Requirement 3.2, 11.3).
    public static func formatTemperatureSensor(
        _ sensor: SensorReading,
        unit: TemperatureUnit = .celsius,
        fractionDigits: Int = 1
    ) -> String {
        formatTemperature(sensor.celsius, unit: unit, fractionDigits: fractionDigits)
    }

    /// Network rate display unit.
    public enum NetworkUnit: String, CaseIterable, Identifiable, Codable, Sendable {
        case bytesPerSecond = "bytesPerSecond"
        case bitsPerSecond = "bitsPerSecond"

        public var id: String { rawValue }

        public var displayName: String {
            switch self {
            case .bytesPerSecond: return "Bytes/sec (B/s, KB/s, MB/s)"
            case .bitsPerSecond: return "Bits/sec (bps, Kbps, Mbps)"
            }
        }
    }

    // MARK: Data size

    /// How byte values are grouped for display.
    public enum ByteUnitStandard: String, CaseIterable, Identifiable, Codable, Sendable {
        /// 1 KB = 1000 bytes (SI / decimal).
        case si = "si"
        /// 1 KiB = 1024 bytes (IEC / binary).
        case iec = "iec"

        public var id: String { rawValue }

        public var displayName: String {
            switch self {
            case .si: return "SI / Decimal (1000 B = 1 KB)"
            case .iec: return "IEC / Binary (1024 B = 1 KiB)"
            }
        }
    }

    private static let siSuffixes = ["B", "KB", "MB", "GB", "TB", "PB"]
    private static let iecSuffixes = ["B", "KiB", "MiB", "GiB", "TiB", "PiB"]

    /// Format a byte count into a human-readable string, e.g. "1.50 GB".
    public static func formatBytes(_ bytes: UInt64,
                                   standard: ByteUnitStandard = .iec,
                                   fractionDigits: Int = 2) -> String {
        let base: Double = standard == .si ? 1000 : 1024
        let suffixes = standard == .si ? siSuffixes : iecSuffixes
        var value = Double(bytes)
        var index = 0
        while value >= base && index < suffixes.count - 1 {
            value /= base
            index += 1
        }
        if index == 0 {
            return "\(bytes) \(suffixes[0])"
        }
        return String(format: "%.\(fractionDigits)f %@", value, suffixes[index])
    }

    /// Splits a byte count into value, unit suffix and printf format for `LiveNumber` heroes.
    /// Same scaling and suffixes as `formatBytes`; one fractional digit below 10 when scaled.
    public static func byteComponents(
        _ bytes: UInt64,
        standard: ByteUnitStandard = .iec
    ) -> (value: Double, unit: String, format: String) {
        let base: Double = standard == .si ? 1000 : 1024
        let suffixes = standard == .si ? siSuffixes : iecSuffixes
        var value = Double(bytes)
        var index = 0
        while value >= base && index < suffixes.count - 1 {
            value /= base
            index += 1
        }
        let format = (index > 0 && value < 10.0) ? "%.1f" : "%.0f"
        return (value, suffixes[index], format)
    }

    /// Byte count at reading precision: one decimal below 10, none above ("8.0 GiB", "512 MiB").
    public static func formatBytesCompact(_ bytes: UInt64, standard: ByteUnitStandard = .iec) -> String {
        let parts = byteComponents(bytes, standard: standard)
        return "\(String(format: parts.format, parts.value)) \(parts.unit)"
    }

    /// Convenience SI byte formatter (1000 base).
    public static func formatBytesSI(_ bytes: Int64, fractionDigits: Int = 1) -> String {
        formatBytes(UInt64(max(0, bytes)), standard: .si, fractionDigits: fractionDigits)
    }

    /// Convenience IEC byte formatter (1024 base).
    public static func formatBytesIEC(_ bytes: Int64, fractionDigits: Int = 1) -> String {
        formatBytes(UInt64(max(0, bytes)), standard: .iec, fractionDigits: fractionDigits)
    }

    /// Convert bytes-per-second to bits-per-second (network displays sometimes use bits).
    public static func bytesPerSecToBitsPerSec(_ bytesPerSec: Double) -> Double {
        bytesPerSec * 8.0
    }

    // MARK: - Transfer / Throughput Rates

    private static let bytePerSecSiSuffixes = ["B/s", "KB/s", "MB/s", "GB/s", "TB/s", "PB/s"]
    private static let bytePerSecIecSuffixes = ["B/s", "KiB/s", "MiB/s", "GiB/s", "TiB/s", "PiB/s"]
    private static let bitPerSecSuffixes = ["bps", "Kbps", "Mbps", "Gbps", "Tbps", "Pbps"]

    /// Format a network transfer rate into a human-readable string based on unit and standard (Requirement 11.3).
    public static func formatNetworkRate(
        _ bytesPerSec: Double,
        unit: NetworkUnit = .bytesPerSecond,
        standard: ByteUnitStandard = .iec,
        fractionDigits: Int = 2
    ) -> String {
        guard bytesPerSec.isFinite && !bytesPerSec.isNaN else {
            switch unit {
            case .bytesPerSecond: return "0 B/s"
            case .bitsPerSecond: return "0 bps"
            }
        }

        switch unit {
        case .bytesPerSecond:
            let base: Double = standard == .si ? 1000.0 : 1024.0
            let suffixes = standard == .si ? bytePerSecSiSuffixes : bytePerSecIecSuffixes
            var value = max(0.0, bytesPerSec)
            var index = 0
            while value >= base && index < suffixes.count - 1 {
                value /= base
                index += 1
            }
            if index == 0 && value.rounded() == value {
                return "\(Int(value)) \(suffixes[0])"
            }
            return String(format: "%.\(fractionDigits)f %@", value, suffixes[index])

        case .bitsPerSecond:
            let base: Double = 1000.0
            let suffixes = bitPerSecSuffixes
            var value = max(0.0, bytesPerSecToBitsPerSec(bytesPerSec))
            var index = 0
            while value >= base && index < suffixes.count - 1 {
                value /= base
                index += 1
            }
            if index == 0 && value.rounded() == value {
                return "\(Int(value)) \(suffixes[0])"
            }
            return String(format: "%.\(fractionDigits)f %@", value, suffixes[index])
        }
    }

    /// Format a disk I/O transfer rate (in bytes per second) into a human-readable string.
    public static func formatDiskRate(
        _ bytesPerSec: Double,
        standard: ByteUnitStandard = .iec,
        fractionDigits: Int = 2
    ) -> String {
        formatNetworkRate(bytesPerSec, unit: .bytesPerSecond, standard: standard, fractionDigits: fractionDigits)
    }

    /// Format a transfer rate compactly for menu bar items, e.g. "13 KB/s", "1.6 MB/s", "0 B/s".
    /// Values < 10 with non-zero magnitude use 1 decimal place (e.g. "1.6 MB/s"), while values >= 10 use 0 decimal places (e.g. "13 KB/s").
    public static func formatCompactRate(
        _ bytesPerSec: Double,
        unit: NetworkUnit = .bytesPerSecond,
        standard: ByteUnitStandard = .iec
    ) -> String {
        guard bytesPerSec.isFinite && !bytesPerSec.isNaN && bytesPerSec >= 0 else {
            return unit == .bytesPerSecond ? "0 B/s" : "0 bps"
        }
        let base: Double = (unit == .bytesPerSecond && standard == .si) || unit == .bitsPerSecond ? 1000.0 : 1024.0
        let effectiveVal = unit == .bitsPerSecond ? bytesPerSecToBitsPerSec(bytesPerSec) : bytesPerSec
        var value = max(0.0, effectiveVal)
        var index = 0
        let suffixes = unit == .bitsPerSecond ? bitPerSecSuffixes : (standard == .si ? bytePerSecSiSuffixes : bytePerSecIecSuffixes)
        while value >= base && index < suffixes.count - 1 {
            value /= base
            index += 1
        }
        if index == 0 {
            return "\(Int(value)) \(suffixes[0])"
        }
        if value < 10.0 {
            return String(format: "%.1f %@", value, suffixes[index])
        } else {
            return String(format: "%.0f %@", value, suffixes[index])
        }
    }

    /// Splits a transfer rate into numerical value, unit string, and format specifier for dynamic LiveNumber displays.
    public static func rateComponents(
        _ bytesPerSec: Double,
        unit: NetworkUnit = .bytesPerSecond,
        standard: ByteUnitStandard = .iec
    ) -> (value: Double, unit: String, format: String) {
        guard bytesPerSec.isFinite && !bytesPerSec.isNaN && bytesPerSec >= 0 else {
            return (0.0, unit == .bytesPerSecond ? "B/s" : "bps", "%.0f")
        }
        let base: Double = (unit == .bytesPerSecond && standard == .si) || unit == .bitsPerSecond ? 1000.0 : 1024.0
        let effectiveVal = unit == .bitsPerSecond ? bytesPerSecToBitsPerSec(bytesPerSec) : bytesPerSec
        var value = max(0.0, effectiveVal)
        var index = 0
        let suffixes = unit == .bitsPerSecond ? bitPerSecSuffixes : (standard == .si ? bytePerSecSiSuffixes : bytePerSecIecSuffixes)
        while value >= base && index < suffixes.count - 1 {
            value /= base
            index += 1
        }
        let format = (index > 0 && value < 10.0) ? "%.1f" : "%.0f"
        return (value, suffixes[index], format)
    }

    // MARK: Frequency

    private static let hzSuffixes = ["Hz", "kHz", "MHz", "GHz", "THz"]

    /// Format a frequency in Hertz into a human-readable string, e.g. "2.40 GHz" or "800.00 MHz".
    public static func formatFrequencyHz(_ hz: UInt64, fractionDigits: Int = 2) -> String {
        let base: Double = 1000.0
        var value = Double(hz)
        var index = 0
        while value >= base && index < hzSuffixes.count - 1 {
            value /= base
            index += 1
        }
        if index == 0 {
            return "\(hz) \(hzSuffixes[0])"
        }
        return String(format: "%.\(fractionDigits)f %@", value, hzSuffixes[index])
    }

    // MARK: Fan Speed / RPM

    /// Format a rotational speed in Revolutions Per Minute (RPM) (Requirements 4.1, 11.3).
    public static func formatRPM(_ rpm: Int) -> String {
        "\(groupedCount(rpm)) RPM"
    }

    /// A whole number with thousands separators, e.g. "2,502".
    public static func groupedCount(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        return formatter.string(from: NSNumber(value: max(0, count))) ?? "\(max(0, count))"
    }


    /// Format minimum and maximum fan RPM bounds into a descriptive range string (Requirement 4.2).
    public static func formatFanBounds(min: Int?, max: Int?) -> String? {
        if let min = min, let max = max {
            return "\(formatRPM(min)) – \(formatRPM(max))"
        } else if let max = max {
            return "Max: \(formatRPM(max))"
        } else if let min = min {
            return "Min: \(formatRPM(min))"
        }
        return nil
    }

    // MARK: - System Uptime

    /// Format an uptime interval in seconds into a human-readable string (e.g. "3d 14h 22m", "5h 12m", "42m").
    public static func formatUptime(_ interval: TimeInterval) -> String {
        guard interval > 0 && interval.isFinite else { return "0m" }
        let totalSeconds = Int(interval)
        let days = totalSeconds / 86400
        let hours = (totalSeconds % 86400) / 3600
        let minutes = (totalSeconds % 3600) / 60

        if days > 0 {
            return "\(days)d \(hours)h \(minutes)m"
        } else if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(max(1, minutes))m"
        }
    }

    // MARK: - History Duration Window

    /// Formats the time window represented by a sample buffer given sample count and refresh interval
    /// (e.g. sampleCount: 60, interval: 2.0 -> "2 min", interval: 1.0 -> "1 min", interval: 0.5 -> "30s", interval: 5.0 -> "5 min").
    public static func formatHistoryDuration(sampleCount: Int = 60, interval: TimeInterval = 2.0) -> String {
        guard interval > 0 && interval.isFinite else { return "2 min" }
        let totalSeconds = Int(round(Double(sampleCount) * interval))
        if totalSeconds < 60 {
            return "\(totalSeconds)s"
        } else if totalSeconds % 60 == 0 {
            return "\(totalSeconds / 60) min"
        } else {
            let mins = totalSeconds / 60
            let secs = totalSeconds % 60
            return "\(mins)m \(secs)s"
        }
    }
}




