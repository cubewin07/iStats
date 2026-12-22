import SwiftUI
import AppKit
import iStatsCore

/// The few facts that explain an open lane, in at most four short rows.
struct LaneFacts: View {
    let category: MetricCategory
    let coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    /// Changes with every redraw of the timeline, so the live values follow it.
    let updated: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Instrument.Space.s) {
            if case .unavailable(let reason) = coordinator.categoryAvailability[category] {
                Text(reason)
                    .font(Instrument.Typography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Instrument.Space.xs)
    }

    @ViewBuilder
    private var content: some View {
        switch category {
        case .cpu: if let sample = coordinator.latestCPU?.value { cpu(sample) }
        case .memory: if let sample = coordinator.latestMemory?.value { memory(sample) }
        case .gpu: if let sample = coordinator.latestGPU?.value { gpu(sample) }
        case .thermal, .fan: if let sample = coordinator.latestThermal?.value { heat(sample) }
        case .network: if let sample = coordinator.latestNetwork?.value { network(sample) }
        case .disk: if let sample = coordinator.latestDisk?.value { DiskFacts(sample: sample, preferences: preferences) }
        case .power: if let sample = coordinator.latestPower?.value { power(sample) }
        }
    }

    // MARK: - CPU

    @ViewBuilder
    private func cpu(_ sample: CPUSample) -> some View {
        CoreStrip(sample: sample)
            .frame(height: 24)
        FactGrid(facts: [
            sample.efficiencyUsage.map { Fact("Efficiency", LaneReadout.percent($0)) },
            sample.performanceUsage.map { Fact("Performance", LaneReadout.percent($0)) },
            sample.frequencyHz.flatMap { $0 > 0 ? Fact("Clock", Units.formatFrequencyHz($0)) : nil }
        ])
    }

    // MARK: - Memory

    @ViewBuilder
    private func memory(_ sample: MemorySample) -> some View {
        let app = sample.appMemory ?? sample.active ?? 0
        let parts: [(name: String, bytes: UInt64, opacity: Double)] = [
            ("App", app, 1), ("Wired", sample.wired, 0.7), ("Compressed", sample.compressed, 0.45), ("Cached", sample.cached, 0.22)
        ]
        GeometryReader { proxy in
            HStack(spacing: 1) {
                ForEach(parts, id: \.name) { part in
                    Rectangle()
                        .fill(TraceColor.calm.opacity(part.opacity))
                        .frame(width: max(0, proxy.size.width * Double(part.bytes) / Double(max(sample.total, 1)) - 1))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 8)
        .background(Color.primary.opacity(0.06))
        .accessibilityHidden(true)
        FactGrid(facts: parts.map { part in
            Fact(part.name, LaneReadout.bytes(Double(part.bytes), preferences), swatch: part.opacity)
        } + [
            Fact("Pressure", sample.pressure.displayName, status: StatusThresholds.memory(pressure: sample.pressure)),
            Fact("Swap", LaneReadout.bytes(Double(sample.swapUsed), preferences))
        ])
    }

    // MARK: - GPU

    @ViewBuilder
    private func gpu(_ sample: GPUSample) -> some View {
        FactGrid(facts: [
            sample.rendererUtilization.map { Fact("Renderer", LaneReadout.percent($0)) },
            sample.tilerUtilization.map { Fact("Tiler", LaneReadout.percent($0)) },
            sample.memoryUsed.map { Fact("Memory", LaneReadout.bytes(Double($0), preferences)) },
            sample.coreCount.map { Fact("Cores", "\($0)") }
        ])
    }

    // MARK: - Heat

    @ViewBuilder
    private func heat(_ sample: ThermalSample) -> some View {
        let groups = [MetricSource.cpu, .gpu, .memory, .ssd, .battery].compactMap { source in
            ThermalSensorClassifier.peakCelsius(in: sample, for: source).map {
                Fact(source.displayName, LaneReadout.degrees($0, preferences))
            }
        }
        let fans = (coordinator.latestFan?.value.fans ?? []).map { fan in
            Fact(fan.name, fan.rpm == 0 ? "Off" : Units.formatRPM(fan.rpm))
        }
        FactGrid(facts: groups + fans)
    }

    // MARK: - Network

    @ViewBuilder
    private func network(_ sample: NetworkSample) -> some View {
        let health = sample.connectionHealth
        FactGrid(facts: [
            Fact("Down", LaneReadout.rate(sample.totalBytesInPerSec, .network, preferences)),
            Fact("Up", LaneReadout.rate(sample.totalBytesOutPerSec, .network, preferences)),
            Fact(sample.primaryType?.displayName ?? "Link", sample.wifiDetails?.ssid ?? sample.primaryInterface ?? "Not connected"),
            sample.wifiDetails?.qualityRating.map { Fact("Signal", $0) },
            health?.latencyMs.map { Fact("Latency", "\(Int($0.rounded())) ms") },
            health.flatMap { $0.isProbing ? nil : Fact("Packet loss", LaneReadout.percent($0.packetLossPercent)) }
        ])
    }

    // MARK: - Battery and power

    @ViewBuilder
    private func power(_ sample: PowerSample) -> some View {
        let isCharging = sample.state == .charging
        FactGrid(facts: [
            sample.timeRemaining.flatMap { $0 > 0 ? Fact(isCharging ? "Full in" : "Time left", Units.formatUptime($0)) : nil },
            (sample.systemWatts ?? sample.powerDrawWatts).map { Fact("Mac uses", LaneReadout.watts($0)) },
            sample.hasBattery ? Fact("State", sample.variant.displayName) : nil,
            sample.adapterWatts.flatMap { $0 > 0 ? Fact("Charger", LaneReadout.watts($0)) : nil }
        ])
        let blockers = coordinator.latestProcesses?.value.sleepBlockers ?? []
        if !blockers.isEmpty {
            let names = blockers.reduce(into: [String]()) { names, blocker in
                if !names.contains(blocker.name) { names.append(blocker.name) }
            }
            Text("Keeping it awake: \(names.joined(separator: ", "))")
                .font(Instrument.Typography.body)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .help(blockers.map { "\($0.name): \($0.reason)" }.joined(separator: "\n"))
        }
    }
}

// MARK: - Pieces

struct Fact {
    let label: String
    let value: String
    var status: StatusLevel = .fine
    /// Opacity of the matching part in the composition bar.
    var swatch: Double?

    init(_ label: String, _ value: String, status: StatusLevel = .fine, swatch: Double? = nil) {
        self.label = label
        self.value = value
        self.status = status
        self.swatch = swatch
    }
}

/// Label and value pairs in two columns.
struct FactGrid: View {
    let facts: [Fact]

    init(facts: [Fact?]) {
        self.facts = facts.compactMap { $0 }
    }

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: Instrument.Space.l, alignment: .leading), GridItem(.flexible(), alignment: .leading)],
            alignment: .leading,
            spacing: Instrument.Space.xs
        ) {
            ForEach(Array(facts.prefix(8).enumerated()), id: \.offset) { _, fact in
                HStack(spacing: Instrument.Space.xs) {
                    if let swatch = fact.swatch {
                        Rectangle()
                            .fill(TraceColor.calm.opacity(swatch))
                            .frame(width: 6, height: 6)
                    }
                    Text(fact.label)
                        .foregroundStyle(.secondary)
                        .layoutPriority(-1)
                    Spacer(minLength: Instrument.Space.xxs)
                    Text(fact.value)
                        .foregroundStyle(TraceColor.text(fact.status))
                        .monospacedDigit()
                }
                .font(Instrument.Typography.caption)
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One small column per core, efficiency cores first, with a gap before the performance cores.
struct CoreStrip: View {
    let sample: CPUSample

    var body: some View {
        let cores = sample.perCore
        let split = sample.efficiencyCoreCount.flatMap { $0 > 0 && $0 < cores.count ? $0 : nil }
        Canvas { context, size in
            guard !cores.isEmpty else { return }
            let gap: CGFloat = 2, groupGap: CGFloat = split == nil ? 0 : 8
            let width = (size.width - groupGap - gap * CGFloat(cores.count - 1)) / CGFloat(cores.count)
            for (index, usage) in cores.enumerated() {
                let x = CGFloat(index) * (width + gap) + (split.map { index >= $0 } == true ? groupGap : 0)
                let height = max(1, size.height * min(1, max(0, usage / 100)))
                context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(.primary.opacity(0.06)))
                context.fill(Path(CGRect(x: x, y: size.height - height, width: width, height: height)), with: .color(TraceColor.calm))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Cores")
        .accessibilityValue(cores.map(LaneReadout.percent).joined(separator: ", "))
    }
}

/// Free space, then other volumes with eject.
private struct DiskFacts: View {
    let sample: DiskSample
    @ObservedObject var preferences: PreferencesStore

    @State private var ejectError: String?

    var body: some View {
        if let boot = sample.volumes.first {
            volumeRow(boot)
        }
        ForEach(sample.volumes.dropFirst().prefix(2), id: \.mountPoint) { volume in
            volumeRow(volume)
        }
        if let ejectError {
            Text(ejectError)
                .font(Instrument.Typography.caption)
                .foregroundStyle(TraceColor.problem)
                .lineLimit(1)
        } else if sample.health?.needsAttention == true {
            Text("The SSD reports a health warning. Check your backups.")
                .font(Instrument.Typography.caption)
                .foregroundStyle(TraceColor.problem)
        } else if let io = sample.io {
            FactGrid(facts: [
                Fact("Read", LaneReadout.rate(io.bytesReadPerSec, .disk, preferences)),
                Fact("Write", LaneReadout.rate(io.bytesWrittenPerSec, .disk, preferences))
            ])
        }
    }

    private func volumeRow(_ volume: VolumeCapacity) -> some View {
        let used = volume.total > 0 ? Double(volume.used) / Double(volume.total) : 0
        return HStack(spacing: Instrument.Space.m) {
            Text(volume.name)
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .leading)
            GeometryReader { proxy in
                Rectangle()
                    .fill(Color.primary.opacity(0.06))
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(TraceColor.bar(StatusThresholds.disk(usedPercent: used * 100)))
                            .frame(width: proxy.size.width * used)
                    }
            }
            .frame(height: 6)
            Text("\(LaneReadout.bytes(Double(volume.free), preferences, digits: 0)) free")
                .monospacedDigit()
            if volume.mountPoint.hasPrefix("/Volumes/") {
                Button { eject(volume) } label: { Image(systemName: "eject") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Eject \(volume.name)")
                    .accessibilityLabel("Eject \(volume.name)")
            }
        }
        .font(Instrument.Typography.caption)
        .lineLimit(1)
        .frame(height: 16)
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
