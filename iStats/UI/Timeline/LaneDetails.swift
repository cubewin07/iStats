import SwiftUI
import iStatsCore

/// Full specs of the open lane.
struct LaneDetails: View {
    let category: MetricCategory
    let coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    /// Changes with every redraw of the timeline, so the live values follow it.
    let updated: Date

    private struct Row {
        let label: String
        let value: String
        var isCopyable = false
    }

    var body: some View {
        let rows = rows
        VStack(spacing: 0) {
            if rows.isEmpty {
                Text("Nothing more to show")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(row.label)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: Instrument.Space.m)
                    if row.isCopyable {
                        Text(row.value).copyable(text: row.value)
                    } else {
                        Text(row.value)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
                // Four and a bit rows fit, so the cut-off one shows that the list scrolls.
                .frame(height: 22)
                .accessibilityElement(children: .combine)
            }
        }
        .font(Instrument.Typography.body)
    }

    private func bytes(_ value: UInt64) -> String { LaneReadout.bytes(Double(value), preferences) }
    private func rate(_ value: Double) -> String { LaneReadout.rate(value, .disk, preferences) }
    private func degrees(_ value: Double) -> String { LaneReadout.degrees(value, preferences) }

    private var rows: [Row] {
        var rows: [Row] = []
        func add(_ label: String, _ value: String?, copyable: Bool = false) {
            if let value { rows.append(Row(label: label, value: value, isCopyable: copyable)) }
        }
        switch category {
        case .cpu:
            guard let sample = coordinator.latestCPU?.value else { break }
            add("Apps", LaneReadout.percent(sample.user))
            add("System", LaneReadout.percent(sample.system))
            add("Load over 1, 5, 15 min", sample.loadAverage.map {
                String(format: "%.2f   %.2f   %.2f", $0.oneMinute, $0.fiveMinute, $0.fifteenMinute)
            })
            add("Uptime", Units.formatUptime(ProcessInfo.processInfo.systemUptime))
            add("Chip", coordinator.latestGPU?.value.deviceName)
        case .memory:
            guard let sample = coordinator.latestMemory?.value else { break }
            add("Installed", bytes(sample.total))
            add("Free", bytes(sample.free))
            add("Swap used", bytes(sample.swapUsed))
            add("Swap file size", sample.swapTotal.flatMap { $0 > 0 ? bytes($0) : nil })
            add("Swap in", sample.swapInBytesPerSec.map(rate))
            add("Swap out", sample.swapOutBytesPerSec.map(rate))
            add("Page in", sample.pageInBytesPerSec.map(rate))
            add("Page out", sample.pageOutBytesPerSec.map(rate))
        case .gpu:
            guard let sample = coordinator.latestGPU?.value else { break }
            add("Chip", sample.deviceName)
            add("Power", sample.powerWatts.map(LaneReadout.watts))
            add("Temperature", sample.tempCelsius.map(degrees))
            add("Allocated memory", sample.allocatedMemory.map(bytes))
            add("Recommended limit", sample.recommendedMaxMemory.map(bytes))
            add("Metal", sample.metalFeatureSet)
            add("Hardware ray tracing", sample.supportsRaytracing.map { $0 ? "Yes" : "No" })
            for (index, display) in (sample.displayDescriptions ?? []).enumerated() { add("Display \(index + 1)", display) }
        case .thermal, .fan:
            guard let sample = coordinator.latestThermal?.value else { break }
            add("Thermal state", sample.pressure?.displayName)
            for fan in coordinator.latestFan?.value.fans ?? [] {
                add("\(fan.name) range", Units.formatFanBounds(min: fan.minRPM, max: fan.maxRPM))
            }
            for sensor in sample.sensors.sorted(by: { $0.celsius > $1.celsius }) { add(sensor.name, degrees(sensor.celsius)) }
        case .network:
            guard let sample = coordinator.latestNetwork?.value else { break }
            let wifi = sample.wifiDetails
            add("IP address", sample.localIPv4, copyable: true)
            add("Router", sample.gatewayIPv4, copyable: true)
            add("DNS", sample.primaryDNS, copyable: true)
            add("Channel", wifi?.channel.map { [String($0), wifi?.band].compactMap { $0 }.joined(separator: ", ") })
            add("Link rate", wifi?.txRate.map { "\(Int($0.rounded())) Mbps" })
            add("Signal and noise", wifi?.rssi.map { rssi in "\(rssi) dBm" + (wifi?.noise.map { ", \($0) dBm" } ?? "") })
            add("Received since startup", bytes(sample.totalBytesIn))
            add("Sent since startup", bytes(sample.totalBytesOut))
            for item in sample.interfaces where item.bytesInPerSec + item.bytesOutPerSec > 0 {
                add("\(item.interfaceName), \(item.type.displayName)", "↓ \(LaneReadout.rate(item.bytesInPerSec, .network, preferences))  ↑ \(LaneReadout.rate(item.bytesOutPerSec, .network, preferences))")
            }
        case .disk:
            guard let sample = coordinator.latestDisk?.value else { break }
            add("Capacity", sample.volumes.first.map { bytes($0.total) })
            add("Operations", sample.io.map { "\(Int($0.readOpsPerSec.rounded())) reads/s, \(Int($0.writeOpsPerSec.rounded())) writes/s" })
            if let health = sample.health {
                add("SSD wear", "\(health.percentageUsed)% used")
                add("SSD spare blocks", "\(health.availableSparePercent)%")
                add("SSD total written", bytes(health.bytesWritten))
                add("SSD powered on", "\(health.powerOnHours) h")
                add("SSD temperature", health.temperatureCelsius.map { degrees(Double($0)) })
            }
            for volume in sample.volumes.dropFirst() { add(volume.name, volume.mountPoint, copyable: true) }
        case .power:
            guard let sample = coordinator.latestPower?.value else { break }
            for accessory in sample.accessories { add(accessory.name, "\(accessory.percent)%") }
            add("Maximum capacity", sample.healthPercentage.map(LaneReadout.percent))
            add("Charge cycles", sample.cycleCount.map { cycles in sample.designCycleCount.map { "\(cycles) of \($0)" } ?? "\(cycles)" })
            add("Condition", sample.condition)
            add("Voltage", sample.voltageVolts.map { String(format: "%.2f V", $0) })
            add("Current", sample.amperageMilliAmps.map { "\(Int($0.rounded())) mA" })
            add("Battery temperature", coordinator.latestThermal.flatMap { ThermalSensorClassifier.peakCelsius(in: $0.value, for: .battery) }.map(degrees))
            add("Charger", sample.adapterName)
        }
        return rows
    }
}
