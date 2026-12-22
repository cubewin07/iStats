import SwiftUI
import iStatsCore

/// Text and status of a lane, now or at a bar.
@MainActor
enum LaneReadout {
    static func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }

    static func watts(_ value: Double) -> String { String(format: value < 10 ? "%.1f W" : "%.0f W", value) }

    static func degrees(_ celsius: Double, _ preferences: PreferencesStore) -> String {
        Units.formatTemperature(celsius, unit: preferences.temperatureUnit, fractionDigits: 0)
    }

    static func bytes(_ value: Double, _ preferences: PreferencesStore, digits: Int = 1) -> String {
        Units.formatBytes(UInt64(max(0, value)), standard: preferences.byteUnitStandard, fractionDigits: digits)
    }

    static func rate(_ value: Double, _ category: MetricCategory, _ preferences: PreferencesStore) -> String {
        category == .network
            ? Units.formatNetworkRate(value, unit: preferences.networkUnit, standard: preferences.byteUnitStandard, fractionDigits: 1)
            : Units.formatDiskRate(value, standard: preferences.byteUnitStandard, fractionDigits: 1)
    }

    /// The value column at a past bar, or `nil` when nothing was recorded.
    static func value(of lane: LaneModel, bar index: Int, coordinator: MetricsCoordinator, preferences: PreferencesStore) -> String? {
        guard let bar = lane.bars[index] else { return nil }
        switch lane.scale {
        case .celsius:
            return degrees(bar.value, preferences)
        case .rate:
            return rate(bar.value + (lane.category == .disk ? bar.secondary ?? 0 : 0), lane.category, preferences)
        case .watts:
            return watts(bar.value)
        case .percent:
            if lane.category == .memory, let total = coordinator.latestMemory?.value.total {
                return bytes(bar.value / 100 * Double(total), preferences)
            }
            return percent(bar.value)
        }
    }

    /// The value column right now.
    static func value(for category: MetricCategory, coordinator: MetricsCoordinator, preferences: PreferencesStore) -> String? {
        if case .unavailable = coordinator.categoryAvailability[category] { return nil }
        switch category {
        case .cpu:
            return coordinator.latestCPU.map { percent($0.value.totalUsage) }
        case .memory:
            return coordinator.latestMemory.map { bytes(Double($0.value.used), preferences) }
        case .gpu:
            return coordinator.latestGPU?.value.utilization.map(percent)
        case .thermal, .fan:
            return coordinator.latestThermal?.value.peakTemperatureCelsius.map { degrees($0, preferences) }
        case .network:
            return coordinator.latestNetwork.map { rate($0.value.totalBytesInPerSec, .network, preferences) }
        case .disk:
            return coordinator.latestDisk?.value.io.map { rate($0.bytesReadPerSec + $0.bytesWrittenPerSec, .disk, preferences) }
        case .power:
            guard let sample = coordinator.latestPower?.value else { return nil }
            return sample.hasBattery ? sample.charge.map(percent) : sample.powerDrawWatts.map(watts)
        }
    }

    static func status(for category: MetricCategory, coordinator: MetricsCoordinator) -> StatusLevel {
        switch category {
        case .cpu:
            return coordinator.latestCPU.map { LaneStatus.status(for: .cpu, value: $0.value.totalUsage) } ?? .fine
        case .memory:
            return coordinator.latestMemory.map { StatusThresholds.memory(pressure: $0.value.pressure) } ?? .fine
        case .gpu:
            return coordinator.latestGPU?.value.utilization.map { LaneStatus.status(for: .gpu, value: $0) } ?? .fine
        case .thermal, .fan:
            guard let sample = coordinator.latestThermal?.value else { return .fine }
            let heat = sample.peakTemperatureCelsius.map { LaneStatus.status(for: .thermal, value: $0) } ?? .fine
            return max(heat, sample.pressure.map(StatusThresholds.thermalPressure) ?? .fine)
        case .network:
            guard let health = coordinator.latestNetwork?.value.connectionHealth, !health.isProbing else { return .fine }
            return health.status == .disconnected ? .warning : .fine
        case .disk:
            guard let boot = coordinator.latestDisk?.value.volumes.first, boot.total > 0 else { return .fine }
            return StatusThresholds.disk(usedPercent: Double(boot.used) / Double(boot.total) * 100)
        case .power:
            guard let sample = coordinator.latestPower?.value, sample.hasBattery, let charge = sample.charge,
                  sample.state == .discharging else { return .fine }
            return LaneStatus.battery(charge: charge)
        }
    }

    /// The few words the quiet menu bar item shows for a problem, such as "Memory 92%".
    static func problemText(for category: MetricCategory, coordinator: MetricsCoordinator, preferences: PreferencesStore) -> String {
        let title = LaneModel.title(for: category, hasBattery: coordinator.latestPower?.value.hasBattery ?? true)
        switch category {
        case .network:
            return "No network"
        case .memory:
            return [title, gauge(for: .memory, coordinator: coordinator).map { percent($0 * 100) }].compactMap { $0 }.joined(separator: " ")
        case .disk:
            return [title, rowText(for: .disk, coordinator: coordinator, preferences: preferences)].compactMap { $0 }.joined(separator: " ")
        default:
            return [title, value(for: category, coordinator: coordinator, preferences: preferences)].compactMap { $0 }.joined(separator: " ")
        }
    }

    /// How full the metric's ring is, 0 to 1. Network has no maximum and so no ring.
    static func gauge(for category: MetricCategory, coordinator: MetricsCoordinator) -> Double? {
        if case .unavailable = coordinator.categoryAvailability[category] { return nil }
        switch category {
        case .cpu:
            return coordinator.latestCPU.map { $0.value.totalUsage / 100 }
        case .memory:
            return coordinator.latestMemory.flatMap { $0.value.total > 0 ? Double($0.value.used) / Double($0.value.total) : nil }
        case .gpu:
            return coordinator.latestGPU?.value.utilization.map { $0 / 100 }
        case .thermal, .fan:
            return coordinator.latestThermal?.value.peakTemperatureCelsius.map(LaneScale.celsius.fraction)
        case .disk:
            return coordinator.latestDisk?.value.volumes.first.flatMap { $0.total > 0 ? Double($0.used) / Double($0.total) : nil }
        case .power:
            guard let sample = coordinator.latestPower?.value else { return nil }
            return sample.hasBattery ? sample.charge.map { $0 / 100 } : sample.powerDrawWatts.map(LaneScale.watts.fraction)
        case .network:
            return nil
        }
    }

    static func heatWord(coordinator: MetricsCoordinator) -> String? {
        guard let peak = coordinator.latestThermal?.value.peakTemperatureCelsius else { return nil }
        switch status(for: .thermal, coordinator: coordinator) {
        case .critical: return "Too hot"
        case .warning: return "Hot"
        case .fine, .elevated: return peak < 65 ? "Cool" : "Warm"
        }
    }

    /// The short text of a row under the rings.
    static func rowText(for category: MetricCategory, coordinator: MetricsCoordinator, preferences: PreferencesStore) -> String? {
        if case .unavailable = coordinator.categoryAvailability[category] { return nil }
        switch category {
        case .network:
            guard let sample = coordinator.latestNetwork?.value else { return nil }
            if status(for: .network, coordinator: coordinator) >= .warning { return "Not connected" }
            return "↓ \(rate(sample.totalBytesInPerSec, .network, preferences))   ↑ \(rate(sample.totalBytesOutPerSec, .network, preferences))"
        case .disk:
            return coordinator.latestDisk?.value.volumes.first.map { "\(bytes(Double($0.free), preferences, digits: 0)) free" }
        case .power:
            guard let sample = coordinator.latestPower?.value, sample.hasBattery, let charge = sample.charge else {
                return value(for: category, coordinator: coordinator, preferences: preferences)
            }
            let time = sample.timeRemaining.flatMap { $0 > 0 ? Units.formatUptime($0) : nil }
            return [percent(charge), sample.state == .charging ? "charging" : time].compactMap { $0 }.joined(separator: ", ")
        default:
            return value(for: category, coordinator: coordinator, preferences: preferences)
        }
    }

    static func appValue(_ value: Double, category: MetricCategory?, preferences: PreferencesStore) -> String {
        switch category {
        case .memory?: return bytes(value, preferences)
        case .disk?: return rate(value, .disk, preferences)
        case .power?: return watts(value)
        default: return value < 1 ? "<1%" : percent(value)
        }
    }
}
