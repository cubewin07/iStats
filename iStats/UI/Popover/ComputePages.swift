import SwiftUI
import iStatsCore

/// Common frame of a category page: availability handling, hero, then blocks.
struct CategoryPage<Sample, Content: View>: View {
    let availability: Availability?
    let sample: Sample?
    @ViewBuilder let content: (Sample) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Instrument.Space.l) {
            if case .unavailable(let reason) = availability {
                PageNotice(systemImage: "exclamationmark.circle", text: reason)
            } else if let sample {
                content(sample)
            } else {
                PageNotice(systemImage: "hourglass", text: "Waiting for the first reading")
            }
        }
    }
}

/// The one big number of a page, with its context line.
struct Hero: View {
    let value: String
    var unit: String = ""
    var context: String?
    var status: StatusLevel = .fine

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Instrument.Space.xs) {
            Text(value)
                .font(Instrument.Typography.display)
                .foregroundStyle(PageStyle.valueColor(for: status))
                .contentTransition(.identity)
            if !unit.isEmpty {
                Text(unit)
                    .font(Instrument.Typography.unit)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Instrument.Space.m)
            if let context {
                Text(context)
                    .font(Instrument.Typography.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .lineLimit(2)
        .accessibilityElement(children: .combine)
    }
}

/// Top apps block; hidden until there is something to show.
struct TopApps: View {
    let title: String
    let apps: [ProcessInfoItem]
    let value: (ProcessInfoItem) -> String

    var body: some View {
        if !apps.isEmpty {
            PageBlock(title) {
                ForEach(apps.prefix(4)) { app in
                    AppRow(pid: app.pid, bundleID: app.bundleID, name: app.name, value: value(app))
                }
            }
        }
    }
}

extension ProcessSample {
    /// Apps that would read as more than 0%. The first sample has no CPU delta, so it lists none.
    var busyCPU: [ProcessInfoItem] { topCPU.filter { $0.cpuPercent >= 0.5 } }
}

func percentText(_ value: Double) -> String {
    "\(Int(value.rounded()))%"
}

// MARK: - CPU

struct CPUPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    @Binding var expanded: Bool

    var body: some View {
        CategoryPage(availability: coordinator.categoryAvailability[.cpu], sample: coordinator.latestCPU?.value) { sample in
            let status = StatusThresholds.cpuPanel(
                usagePercent: sample.totalUsage,
                loadOneMinute: sample.loadAverage?.oneMinute,
                coreCount: sample.perCore.count
            )
            Hero(value: "\(Int(sample.totalUsage.rounded()))", unit: "%", context: context(sample), status: status)

            PageChart(
                category: .cpu,
                preferences: preferences,
                coordinator: coordinator,
                key: .cpuUser,
                format: percentText,
                mode: { $0.stacked(.cpuUser, .cpuSystem) }
            )

            PageBlock("Cores", term: sample.performanceCoreCount == nil ? nil : .peCores) {
                CoreBars(sample: sample)
            }

            TopApps(title: "Using the most", apps: coordinator.latestProcesses?.value.busyCPU ?? []) {
                percentText($0.cpuPercent)
            }

            DetailDisclosure(title: "Details", isExpanded: $expanded) {
                ValueRow(label: "User", value: percentText(sample.user))
                ValueRow(label: "System", value: percentText(sample.system))
                ValueRow(label: "Idle", value: percentText(sample.idle))
                if let load = sample.loadAverage {
                    ValueRow(
                        label: "Load 1 / 5 / 15 min",
                        value: String(format: "%.2f  %.2f  %.2f", load.oneMinute, load.fiveMinute, load.fifteenMinute)
                    )
                }
                if let frequency = sample.frequencyHz, frequency > 0 {
                    ValueRow(label: "Performance core clock", value: Units.formatFrequencyHz(frequency))
                }
            }
        }
    }

    private func context(_ sample: CPUSample) -> String {
        var parts: [String] = []
        if let p = sample.performanceUsage { parts.append("Performance \(percentText(p))") }
        if let e = sample.efficiencyUsage { parts.append("Efficiency \(percentText(e))") }
        if parts.isEmpty, let load = sample.loadAverage {
            parts.append(String(format: "Load %.2f", load.oneMinute))
        }
        return parts.joined(separator: "\n")
    }
}

/// One bar per core, efficiency cores first, separated by a gap.
struct CoreBars: View {
    let sample: CPUSample

    private var groups: [(name: String, values: [Double])] {
        let e = sample.efficiencyCoreCount ?? 0
        let p = sample.performanceCoreCount ?? 0
        guard e > 0, p > 0, e + p == sample.perCore.count else {
            return [("\(sample.perCore.count) cores", sample.perCore)]
        }
        return [
            ("\(e) efficiency", Array(sample.perCore.prefix(e))),
            ("\(p) performance", Array(sample.perCore.suffix(p)))
        ]
    }

    var body: some View {
        let count = max(sample.perCore.count, 1)
        VStack(spacing: Instrument.Space.xs) {
            GeometryReader { proxy in
                let groupGap: CGFloat = 8
                let barGap: CGFloat = 2
                let gaps = CGFloat(groups.count - 1) * groupGap + CGFloat(count - groups.count) * barGap
                let width = max(1, (proxy.size.width - gaps) / CGFloat(count))
                HStack(alignment: .bottom, spacing: groupGap) {
                    ForEach(groups, id: \.name) { group in
                        HStack(alignment: .bottom, spacing: barGap) {
                            ForEach(Array(group.values.enumerated()), id: \.offset) { index, value in
                                ZStack(alignment: .bottom) {
                                    Rectangle().fill(Color.primary.opacity(0.08))
                                    Rectangle()
                                        .fill(PageStyle.accent)
                                        .frame(height: proxy.size.height * CGFloat(min(100, max(0, value)) / 100))
                                }
                                .frame(width: width)
                                .clipShape(RoundedRectangle(cornerRadius: 2))
                                .help("\(group.name) core \(index + 1): \(percentText(value))")
                                .accessibilityLabel("\(group.name) core \(index + 1)")
                                .accessibilityValue(percentText(value))
                            }
                        }
                    }
                }
            }
            .frame(height: 32)

            HStack {
                ForEach(groups, id: \.name) { group in
                    Text(group.name)
                    if group.name != groups.last?.name { Spacer() }
                }
                if groups.count == 1 { Spacer() }
            }
            .font(Instrument.Typography.micro)
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Memory

struct MemoryPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    @Binding var expanded: Bool

    private func bytes(_ value: UInt64) -> String {
        Units.formatBytes(value, standard: preferences.byteUnitStandard, fractionDigits: 1)
    }

    private func rate(_ value: Double) -> String {
        Units.formatDiskRate(value, standard: preferences.byteUnitStandard, fractionDigits: 1)
    }

    var body: some View {
        CategoryPage(availability: coordinator.categoryAvailability[.memory], sample: coordinator.latestMemory?.value) { sample in
            let status = StatusThresholds.memory(sample: sample)
            let used = Units.byteComponents(sample.used, standard: preferences.byteUnitStandard)
            Hero(
                value: String(format: "%.1f", used.value),
                unit: used.unit,
                context: "of \(bytes(sample.total))\nPressure \(sample.pressure.displayName.lowercased())",
                status: status
            )

            PageChart(
                category: .memory,
                preferences: preferences,
                coordinator: coordinator,
                key: .memoryUsedPercent,
                format: percentText,
                mode: { $0.single(.memoryUsedPercent, fixedMax: 100) }
            )

            PageBlock("Breakdown", term: .memoryPressure) {
                CompositionBar(parts: parts(sample))
            }

            TopApps(title: "Using the most", apps: coordinator.latestProcesses?.value.topMemory ?? []) {
                bytes($0.memoryBytes)
            }

            DetailDisclosure(title: "Swap and paging", isExpanded: $expanded) {
                ValueRow(label: "Swap used", value: bytes(sample.swapUsed))
                if let total = sample.swapTotal, total > 0 {
                    ValueRow(label: "Swap file size", value: bytes(total))
                }
                if let value = sample.swapInBytesPerSec {
                    ValueRow(label: "Swap in", value: rate(value))
                }
                if let value = sample.swapOutBytesPerSec {
                    ValueRow(label: "Swap out", value: rate(value))
                }
                if let value = sample.pageInBytesPerSec {
                    ValueRow(label: "Page in", value: rate(value))
                }
                if let value = sample.pageOutBytesPerSec {
                    ValueRow(label: "Page out", value: rate(value))
                }
            }
        }
    }

    private func parts(_ sample: MemorySample) -> [CompositionBar.Part] {
        let app = sample.appMemory ?? sample.active ?? 0
        let entries: [(String, UInt64, Color)] = [
            ("App", app, PageStyle.accent),
            ("Wired", sample.wired, PageStyle.accent.opacity(0.7)),
            ("Compressed", sample.compressed, PageStyle.accent.opacity(0.45)),
            ("Cached", sample.cached, Color.primary.opacity(0.25)),
            ("Free", sample.free, Color.primary.opacity(0.1))
        ]
        return entries.map { CompositionBar.Part(label: $0.0, value: Double($0.1), text: bytes($0.1), color: $0.2) }
    }
}

// MARK: - GPU

struct GPUPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    @Binding var expanded: Bool

    private func bytes(_ value: UInt64) -> String {
        Units.formatBytes(value, standard: preferences.byteUnitStandard, fractionDigits: 1)
    }

    var body: some View {
        CategoryPage(availability: coordinator.categoryAvailability[.gpu], sample: coordinator.latestGPU?.value) { sample in
            let usage = sample.utilization
            Hero(
                value: usage.map { "\(Int($0.rounded()))" } ?? "—",
                unit: usage == nil ? "" : "%",
                context: [sample.deviceName, sample.coreCount.map { "\($0) cores" }].compactMap { $0 }.joined(separator: "\n"),
                status: StatusThresholds.gpuPanel(utilizationPercent: usage ?? 0, recoveryCount: sample.recoveryCount ?? 0)
            )

            PageChart(
                category: .gpu,
                preferences: preferences,
                coordinator: coordinator,
                key: .gpuUtilization,
                format: percentText,
                mode: { $0.single(.gpuUtilization, fixedMax: 100) }
            )

            if sample.rendererUtilization != nil || sample.tilerUtilization != nil {
                PageBlock("Engines") {
                    if let renderer = sample.rendererUtilization {
                        MeterRow(label: "Renderer", fraction: renderer / 100, value: percentText(renderer))
                    }
                    if let tiler = sample.tilerUtilization {
                        MeterRow(label: "Tiler", fraction: tiler / 100, value: percentText(tiler))
                    }
                }
            }

            if let used = sample.memoryUsed, let limit = sample.recommendedMaxMemory, limit > 0 {
                PageBlock(sample.isUnifiedMemory == true ? "Unified memory" : "Video memory") {
                    MeterRow(label: "In use", fraction: Double(used) / Double(limit), value: bytes(used))
                }
            }

            TopApps(title: "Using the most", apps: coordinator.latestProcesses?.value.topGPU ?? []) {
                percentText($0.gpuPercent)
            }

            DetailDisclosure(title: "Details", isExpanded: $expanded) {
                if let value = sample.allocatedMemory {
                    ValueRow(label: "Allocated memory", value: bytes(value))
                }
                if let value = sample.recommendedMaxMemory {
                    ValueRow(label: "Recommended limit", value: bytes(value))
                }
                if let value = sample.powerWatts {
                    ValueRow(label: "Power", value: String(format: "%.1f W", value))
                }
                if let value = sample.tempCelsius {
                    ValueRow(label: "Temperature", value: Units.formatTemperature(value, unit: preferences.temperatureUnit, fractionDigits: 0))
                }
                if let value = sample.metalFeatureSet {
                    ValueRow(label: "Metal", value: value)
                }
                if let value = sample.supportsRaytracing {
                    ValueRow(label: "Hardware ray tracing", value: value ? "Yes" : "No")
                }
                ForEach(Array((sample.displayDescriptions ?? []).enumerated()), id: \.offset) { index, display in
                    ValueRow(label: "Display \(index + 1)", value: display)
                }
            }
        }
    }
}
