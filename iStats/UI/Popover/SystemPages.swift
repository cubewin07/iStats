import SwiftUI
import AppKit
import iStatsCore

// MARK: - Thermals (temperature and fans)

struct ThermalsPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    @Binding var expanded: Bool

    private var unit: Units.TemperatureUnit { preferences.temperatureUnit }

    private func degrees(_ celsius: Double) -> String {
        Units.formatTemperature(celsius, unit: unit, fractionDigits: 0)
    }

    var body: some View {
        CategoryPage(availability: coordinator.categoryAvailability[.thermal], sample: coordinator.latestThermal?.value) { sample in
            let peak = sample.peakTemperatureCelsius
            let status = sample.pressure.map { StatusThresholds.thermalPressure($0) } ?? .fine
            Hero(
                value: peak.map { "\(Int((unit == .fahrenheit ? Units.celsiusToFahrenheit($0) : $0).rounded()))" } ?? "—",
                unit: peak == nil ? "" : unit.symbol,
                context: "Hottest sensor" + (sample.pressure.map { "\nThermal state \($0.displayName.lowercased())" } ?? ""),
                status: status
            )

            PageChart(
                category: .thermal,
                preferences: preferences,
                coordinator: coordinator,
                key: .thermalPeakCelsius,
                format: { degrees($0) },
                mode: { $0.single(.thermalPeakCelsius, floor: 30) }
            )

            let groups = groups(sample)
            if !groups.isEmpty {
                PageBlock("Components", term: .thermalState) {
                    ForEach(groups, id: \.source) { group in
                        MeterRow(label: group.source.displayName, fraction: (group.peak - 20) / 90, value: degrees(group.peak))
                    }
                }
            }

            fans

            DetailDisclosure(title: "All sensors (\(sample.sensors.count))", isExpanded: $expanded) {
                if sample.sensors.isEmpty {
                    Text("This Mac does not expose individual sensors.")
                        .font(Instrument.Typography.body)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(sample.sensors.sorted { $0.celsius > $1.celsius }.enumerated()), id: \.offset) { _, sensor in
                    ValueRow(label: sensor.name, value: degrees(sensor.celsius))
                }
            }
        }
    }

    private func groups(_ sample: ThermalSample) -> [(source: MetricSource, peak: Double)] {
        [MetricSource.cpu, .gpu, .memory, .ssd, .battery].compactMap { source in
            ThermalSensorClassifier.peakCelsius(in: sample, for: source).map { (source, $0) }
        }
    }

    @ViewBuilder
    private var fans: some View {
        if let readings = coordinator.latestFan?.value.fans, !readings.isEmpty {
            PageBlock("Fans", trailing: "Controlled by macOS", term: .fanRpmRange) {
                ForEach(Array(readings.enumerated()), id: \.offset) { _, fan in
                    let low = Double(fan.minRPM ?? 0)
                    let high = Double(fan.maxRPM ?? 0)
                    MeterRow(
                        label: fan.name,
                        fraction: high > low ? (Double(fan.rpm) - low) / (high - low) : 0,
                        value: fan.rpm == 0 ? "Off" : Units.formatRPM(fan.rpm),
                        status: high > low ? StatusThresholds.fan(rpm: Double(fan.rpm), minRPM: low, maxRPM: high) : .fine
                    )
                    .help(Units.formatFanBounds(min: fan.minRPM, max: fan.maxRPM) ?? "")
                }
            }
        }
    }
}

// MARK: - Network

struct NetworkPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    @Binding var expanded: Bool

    private func rate(_ value: Double) -> String {
        Units.formatNetworkRate(value, unit: preferences.networkUnit, standard: preferences.byteUnitStandard, fractionDigits: 1)
    }

    private func bytes(_ value: UInt64) -> String {
        Units.formatBytes(value, standard: preferences.byteUnitStandard, fractionDigits: 1)
    }

    var body: some View {
        CategoryPage(availability: coordinator.categoryAvailability[.network], sample: coordinator.latestNetwork?.value) { sample in
            let selected = preferences.networkInterfaceSelection.flatMap { name in
                sample.interfaces.first { $0.interfaceName == name }
            }
            HStack(alignment: .firstTextBaseline) {
                direction("Download", "↓", selected?.bytesInPerSec ?? sample.totalBytesInPerSec)
                Spacer()
                direction("Upload", "↑", selected?.bytesOutPerSec ?? sample.totalBytesOutPerSec)
                Spacer()
            }

            PageChart(
                category: .network,
                preferences: preferences,
                coordinator: coordinator,
                key: .networkInBytesPerSec,
                format: { rate($0) },
                mode: { $0.mirrored(.networkInBytesPerSec, .networkOutBytesPerSec, floor: 10_240) }
            )

            connection(sample)

            DetailDisclosure(title: "Details", isExpanded: $expanded) {
                details(sample)
            }
        }
    }

    private func direction(_ title: String, _ arrow: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(rate(value))
                .font(Instrument.Typography.displayCompact)
            Text("\(arrow) \(title)")
                .font(Instrument.Typography.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func connection(_ sample: NetworkSample) -> some View {
        let wifi = sample.wifiDetails
        let health = sample.connectionHealth
        PageBlock("Connection", trailing: health.map { $0.isProbing ? "Checking…" : $0.reason }) {
            ValueRow(
                label: sample.primaryType?.displayName ?? "Link",
                value: wifi?.ssid ?? sample.primaryInterface ?? "Not connected"
            )
            if let percent = wifi?.signalPercent {
                MeterRow(label: "Signal", fraction: Double(percent) / 100, value: wifi?.qualityRating ?? "\(percent)%")
            }
            if let latency = health?.latencyMs {
                ValueRow(label: "Latency", value: "\(Int(latency.rounded())) ms")
            }
            if let health, !health.isProbing {
                ValueRow(label: "Packet loss", value: percentText(health.packetLossPercent))
            }
        }
    }

    @ViewBuilder
    private func details(_ sample: NetworkSample) -> some View {
        if let value = sample.localIPv4 { ValueRow(label: "IP address", value: value, copyable: true) }
        if let value = sample.gatewayIPv4 { ValueRow(label: "Router", value: value, copyable: true) }
        if let value = sample.primaryDNS { ValueRow(label: "DNS", value: value, copyable: true) }
        if let wifi = sample.wifiDetails {
            if let channel = wifi.channel {
                ValueRow(label: "Channel", value: [String(channel), wifi.band].compactMap { $0 }.joined(separator: " · "))
            }
            if let value = wifi.txRate { ValueRow(label: "Link rate", value: "\(Int(value.rounded())) Mbps") }
            if let rssi = wifi.rssi { ValueRow(label: "Signal strength", value: "\(rssi) dBm") }
            if let noise = wifi.noise { ValueRow(label: "Noise", value: "\(noise) dBm") }
        }
        ValueRow(label: "Received since boot", value: bytes(sample.totalBytesIn))
        ValueRow(label: "Sent since boot", value: bytes(sample.totalBytesOut))
        ForEach(sample.interfaces.filter { $0.bytesInPerSec + $0.bytesOutPerSec > 0 }, id: \.interfaceName) { item in
            ValueRow(
                label: "\(item.interfaceName) (\(item.type.displayName))",
                value: "↓ \(rate(item.bytesInPerSec))  ↑ \(rate(item.bytesOutPerSec))"
            )
        }
    }
}

// MARK: - Disk

struct DiskPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    @Binding var expanded: Bool

    @State private var ejectError: String?

    private func bytes(_ value: UInt64) -> String {
        Units.formatBytes(value, standard: preferences.byteUnitStandard, fractionDigits: 1)
    }

    private func rate(_ value: Double) -> String {
        Units.formatDiskRate(value, standard: preferences.byteUnitStandard, fractionDigits: 1)
    }

    var body: some View {
        CategoryPage(availability: coordinator.categoryAvailability[.disk], sample: coordinator.latestDisk?.value) { sample in
            if let boot = sample.volumes.first {
                let usedPercent = boot.total > 0 ? Double(boot.used) / Double(boot.total) * 100 : 0
                let status = StatusThresholds.disk(usedPercent: usedPercent)
                let free = Units.byteComponents(boot.free, standard: preferences.byteUnitStandard)
                Hero(
                    value: String(format: free.format, free.value),
                    unit: "\(free.unit) free",
                    context: "\(boot.name)\n\(bytes(boot.used)) of \(bytes(boot.total))",
                    status: status
                )
                MeterTrack(fraction: usedPercent / 100, color: PageStyle.tint(for: status))
                    .accessibilityLabel("\(percentText(usedPercent)) used")
            }

            PageChart(
                category: .disk,
                preferences: preferences,
                coordinator: coordinator,
                key: .diskReadBytesPerSec,
                format: { rate($0) },
                mode: { $0.mirrored(.diskReadBytesPerSec, .diskWriteBytesPerSec, floor: 1_048_576) }
            )

            if let io = sample.io {
                HStack {
                    Text("Read \(rate(io.bytesReadPerSec))")
                    Spacer()
                    Text("Write \(rate(io.bytesWrittenPerSec))")
                }
                .font(Instrument.Typography.value)
                .foregroundStyle(.secondary)
            }

            if sample.volumes.count > 1 {
                PageBlock("Other volumes") {
                    ForEach(sample.volumes.dropFirst(), id: \.mountPoint) { volume in
                        volumeRow(volume)
                    }
                    if let ejectError {
                        Text(ejectError)
                            .font(Instrument.Typography.caption)
                            .foregroundStyle(CategoryPalette.statusColor(for: .warning))
                    }
                }
            }

            if sample.health?.needsAttention == true {
                Text("The SSD is reporting a health warning. Check your backups.")
                    .font(Instrument.Typography.caption)
                    .foregroundStyle(CategoryPalette.statusColor(for: .warning))
            }

            TopApps(title: "Using the disk", apps: coordinator.latestProcesses?.value.topDisk ?? []) {
                rate($0.diskBytesPerSec)
            }

            DetailDisclosure(title: "Details", isExpanded: $expanded) {
                if let io = sample.io {
                    ValueRow(label: "Read operations", value: "\(Int(io.readOpsPerSec.rounded()))/s")
                    ValueRow(label: "Write operations", value: "\(Int(io.writeOpsPerSec.rounded()))/s")
                }
                if let health = sample.health {
                    ValueRow(label: "SSD wear used", value: "\(health.percentageUsed)%")
                    ValueRow(label: "Spare blocks", value: "\(health.availableSparePercent)%")
                    ValueRow(label: "Total written", value: bytes(health.bytesWritten))
                    ValueRow(label: "Powered on", value: "\(health.powerOnHours) h")
                    if let celsius = health.temperatureCelsius {
                        ValueRow(label: "SSD temperature", value: Units.formatTemperature(Double(celsius), unit: preferences.temperatureUnit, fractionDigits: 0))
                    }
                }
                ForEach(sample.volumes, id: \.mountPoint) { volume in
                    ValueRow(label: volume.name, value: volume.mountPoint, copyable: true)
                }
            }
        }
    }

    private func volumeRow(_ volume: VolumeCapacity) -> some View {
        HStack(spacing: Instrument.Space.s) {
            MeterRow(
                label: volume.name,
                fraction: volume.total > 0 ? Double(volume.used) / Double(volume.total) : 0,
                value: bytes(volume.free)
            )
            if volume.mountPoint.hasPrefix("/Volumes/") {
                HeaderButton(systemImage: "eject", label: "Eject \(volume.name)") {
                    eject(volume)
                }
            }
        }
    }

    private func eject(_ volume: VolumeCapacity) {
        let url = URL(fileURLWithPath: volume.mountPoint)
        let name = volume.name
        ejectError = nil
        // Unmounting blocks until the volume is flushed, so it runs off the main actor.
        Task.detached(priority: .userInitiated) {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
            } catch {
                await MainActor.run { ejectError = "Could not eject \(name). It may be in use." }
            }
        }
    }
}

// MARK: - Battery / Power

struct PowerPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    @Binding var expanded: Bool

    private func watts(_ value: Double) -> String {
        String(format: value < 10 ? "%.1f W" : "%.0f W", value)
    }

    var body: some View {
        CategoryPage(availability: coordinator.categoryAvailability[.power], sample: coordinator.latestPower?.value) { sample in
            if sample.hasBattery {
                battery(sample)
            } else {
                desktop(sample)
            }

            if !sample.accessories.isEmpty {
                PageBlock("Accessories") {
                    ForEach(sample.accessories) { accessory in
                        MeterRow(label: accessory.name, fraction: Double(accessory.percent) / 100, value: "\(accessory.percent)%")
                    }
                }
            }

            let processes = coordinator.latestProcesses?.value
            if let blockers = processes?.sleepBlockers, !blockers.isEmpty {
                PageBlock("Keeping your Mac awake") {
                    ForEach(blockers.prefix(4)) { blocker in
                        AppRow(pid: blocker.pid, bundleID: nil, name: blocker.name, value: blocker.kind.label)
                            .help(blocker.reason)
                    }
                }
            }
            TopApps(title: "Using the most energy", apps: processes?.topEnergy ?? []) {
                watts($0.energyWatts)
            }

            if sample.hasBattery {
                DetailDisclosure(title: "Battery health and electrical", isExpanded: $expanded) {
                    health(sample)
                }
            }
        }
    }

    @ViewBuilder
    private func battery(_ sample: PowerSample) -> some View {
        let charge = sample.charge
        let remaining = sample.timeRemaining.flatMap { time in
            time > 0 ? "\(Units.formatUptime(time)) " + (sample.state == .charging ? "to full" : "left") : nil
        }
        let context = [sample.variant.displayName, remaining].compactMap { $0 }.joined(separator: "\n")
        Hero(
            value: charge.map { "\(Int($0.rounded()))" } ?? "—",
            unit: charge == nil ? "" : "%",
            context: context,
            status: sample.isLowBattery || sample.isPowerDeficit ? .warning : .fine
        )
        PageChart(
            category: .power,
            preferences: preferences,
            coordinator: coordinator,
            key: .powerChargePercent,
            format: percentText,
            mode: { $0.single(.powerChargePercent, fixedMax: 100) }
        )
        let flow = flow(sample)
        if !flow.isEmpty {
            PageBlock("Power flow") {
                ForEach(flow, id: \.0) { row in
                    ValueRow(label: row.0, value: row.1)
                }
            }
        }
    }

    @ViewBuilder
    private func desktop(_ sample: PowerSample) -> some View {
        let draw = sample.systemWatts ?? sample.powerDrawWatts
        Hero(
            value: draw.map { "\(Int($0.rounded()))" } ?? "—",
            unit: draw == nil ? "" : "W",
            context: "AC power" + (sample.adapterWatts.map { "\nSupply \(watts($0))" } ?? "")
        )
        if draw != nil {
            PageChart(
                category: .power,
                preferences: preferences,
                coordinator: coordinator,
                key: .powerWatts,
                format: { watts($0) },
                mode: { $0.single(.powerWatts) }
            )
        }
    }

    private func flow(_ sample: PowerSample) -> [(String, String)] {
        var rows: [(String, String)] = []
        if let adapter = sample.adapterWatts, adapter > 0 {
            rows.append((sample.adapterName ?? "Power adapter", watts(adapter)))
        }
        if let draw = sample.systemWatts ?? sample.powerDrawWatts {
            rows.append(("Mac is drawing", watts(draw)))
        }
        if let volts = sample.voltageVolts, let amps = sample.amperageMilliAmps {
            let batteryWatts = volts * amps / 1000
            if abs(batteryWatts) >= 0.1 {
                rows.append((batteryWatts > 0 ? "Into battery" : "From battery", watts(abs(batteryWatts))))
            }
        }
        return rows
    }

    @ViewBuilder
    private func health(_ sample: PowerSample) -> some View {
        if let value = sample.healthPercentage { ValueRow(label: "Maximum capacity", value: percentText(value)) }
        if let value = sample.cycleCount {
            ValueRow(label: "Cycle count", value: sample.designCycleCount.map { "\(value) of \($0)" } ?? "\(value)")
        }
        if let value = sample.condition { ValueRow(label: "Condition", value: value) }
        if let current = sample.currentMaxCapacity, let design = sample.designCapacity {
            ValueRow(label: "Capacity", value: "\(current) of \(design) mAh")
        }
        if let value = sample.voltageVolts { ValueRow(label: "Voltage", value: String(format: "%.2f V", value)) }
        if let value = sample.amperageMilliAmps { ValueRow(label: "Current", value: "\(Int(value.rounded())) mA") }
        if let thermal = coordinator.latestThermal?.value,
           let value = ThermalSensorClassifier.peakCelsius(in: thermal, for: .battery) {
            ValueRow(label: "Temperature", value: Units.formatTemperature(value, unit: preferences.temperatureUnit, fractionDigits: 0))
        }
    }
}
