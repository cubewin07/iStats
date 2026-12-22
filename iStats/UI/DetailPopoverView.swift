import SwiftUI
import iStatsCore

/// The All-In-One system monitor popover redesigned as an 8-Row Instrument Cluster.
/// Displays glanceable thumbnails, human status verdicts, and precise primary metrics per row,
/// with smooth in-place progressive disclosure expansion on click.
public struct DetailPopoverView: View {
    @ObservedObject public var coordinator: MetricsCoordinator
    @ObservedObject public var preferences: PreferencesStore

    // Optional overrides for testing / previews
    private let overrideCPUSample: CPUSample?
    private let overrideMemorySample: MemorySample?
    private let overrideGPUSample: GPUSample?
    private let overrideNetworkSample: NetworkSample?
    private let overrideDiskSample: DiskSample?
    private let overridePowerSample: PowerSample?
    private let overrideThermalSample: ThermalSample?
    private let overrideFanSample: FanSample?
    private let overrideCPUHistory: [Sample<CPUSample>]?
    private let overrideMemoryHistory: [Sample<MemorySample>]?
    private let overrideGPUHistory: [Sample<GPUSample>]?
    private let overrideNetworkHistory: [Sample<NetworkSample>]?
    private let overrideDiskHistory: [Sample<DiskSample>]?
    private let overridePowerHistory: [Sample<PowerSample>]?
    private let overrideThermalHistory: [Sample<ThermalSample>]?
    private let overrideFanHistory: [Sample<FanSample>]?

    // Expanded category rows in the instrument cluster
    @State private var expandedCategory: MetricCategory?
    @State private var hoveredCategory: MetricCategory?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared,
        cpuSample: CPUSample? = nil,
        memorySample: MemorySample? = nil,
        gpuSample: GPUSample? = nil,
        networkSample: NetworkSample? = nil,
        diskSample: DiskSample? = nil,
        powerSample: PowerSample? = nil,
        thermalSample: ThermalSample? = nil,
        fanSample: FanSample? = nil,
        cpuHistory: [Sample<CPUSample>]? = nil,
        memoryHistory: [Sample<MemorySample>]? = nil,
        gpuHistory: [Sample<GPUSample>]? = nil,
        networkHistory: [Sample<NetworkSample>]? = nil,
        diskHistory: [Sample<DiskSample>]? = nil,
        powerHistory: [Sample<PowerSample>]? = nil,
        thermalHistory: [Sample<ThermalSample>]? = nil,
        fanHistory: [Sample<FanSample>]? = nil
    ) {
        self.coordinator = coordinator
        self.preferences = preferences
        self.overrideCPUSample = cpuSample
        self.overrideMemorySample = memorySample
        self.overrideGPUSample = gpuSample
        self.overrideNetworkSample = networkSample
        self.overrideDiskSample = diskSample
        self.overridePowerSample = powerSample
        self.overrideThermalSample = thermalSample
        self.overrideFanSample = fanSample
        self.overrideCPUHistory = cpuHistory
        self.overrideMemoryHistory = memoryHistory
        self.overrideGPUHistory = gpuHistory
        self.overrideNetworkHistory = networkHistory
        self.overrideDiskHistory = diskHistory
        self.overridePowerHistory = powerHistory
        self.overrideThermalHistory = thermalHistory
        self.overrideFanHistory = fanHistory
    }

    private var currentCPUSample: CPUSample? { overrideCPUSample ?? coordinator.latestCPU?.value }
    private var currentMemorySample: MemorySample? { overrideMemorySample ?? coordinator.latestMemory?.value }
    private var currentGPUSample: GPUSample? { overrideGPUSample ?? coordinator.latestGPU?.value }
    private var currentNetworkSample: NetworkSample? { overrideNetworkSample ?? coordinator.latestNetwork?.value }
    private var currentDiskSample: DiskSample? { overrideDiskSample ?? coordinator.latestDisk?.value }
    private var currentPowerSample: PowerSample? { overridePowerSample ?? coordinator.latestPower?.value }
    private var currentThermalSample: ThermalSample? { overrideThermalSample ?? coordinator.latestThermal?.value }
    private var currentFanSample: FanSample? { overrideFanSample ?? coordinator.latestFan?.value }

    private var currentCPUHistory: [Sample<CPUSample>] { overrideCPUHistory ?? coordinator.cpuHistory }
    private var currentMemoryHistory: [Sample<MemorySample>] { overrideMemoryHistory ?? coordinator.memoryHistory }
    private var currentGPUHistory: [Sample<GPUSample>] { overrideGPUHistory ?? coordinator.gpuHistory }
    private var currentNetworkHistory: [Sample<NetworkSample>] { overrideNetworkHistory ?? coordinator.networkHistory }
    private var currentDiskHistory: [Sample<DiskSample>] { overrideDiskHistory ?? coordinator.diskHistory }
    private var currentPowerHistory: [Sample<PowerSample>] { overridePowerHistory ?? coordinator.powerHistory }
    private var currentThermalHistory: [Sample<ThermalSample>] { overrideThermalHistory ?? coordinator.thermalHistory }
    private var currentFanHistory: [Sample<FanSample>] { overrideFanHistory ?? coordinator.fanHistory }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if preferences.isSamplingPaused {
                SamplingPausedBanner(
                    isAutomatic: coordinator.isAutoPausedByLowPowerMode,
                    resume: { coordinator.resumeSampling() }
                )
            }

            // 8-Row Instrument Cluster
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 5) {
                    if preferences.isCategoryEnabled(.cpu) {
                        instrumentRow(
                            category: .cpu,
                            title: "CPU",
                            verdict: VerdictEvaluator.evaluateCPU(currentCPUSample)
                        ) {
                            CPUSummaryView(sample: currentCPUSample, history: currentCPUHistory, refreshInterval: preferences.refreshInterval)
                        }
                    }

                    if preferences.isCategoryEnabled(.memory) {
                        instrumentRow(
                            category: .memory,
                            title: "Memory",
                            verdict: VerdictEvaluator.evaluateMemory(currentMemorySample, standard: preferences.byteUnitStandard)
                        ) {
                            MemorySummaryView(sample: currentMemorySample, history: currentMemoryHistory, byteStandard: preferences.byteUnitStandard, refreshInterval: preferences.refreshInterval)
                        }
                    }

                    if preferences.isCategoryEnabled(.gpu) {
                        instrumentRow(
                            category: .gpu,
                            title: "GPU",
                            verdict: VerdictEvaluator.evaluateGPU(currentGPUSample)
                        ) {
                            GPUSummaryView(sample: currentGPUSample, history: currentGPUHistory, temperatureUnit: preferences.temperatureUnit, byteStandard: preferences.byteUnitStandard, refreshInterval: preferences.refreshInterval)
                        }
                    }

                    if preferences.isCategoryEnabled(.thermal) {
                        instrumentRow(
                            category: .thermal,
                            title: "Temp",
                            verdict: VerdictEvaluator.evaluateThermal(currentThermalSample, unit: preferences.temperatureUnit)
                        ) {
                            ThermalSummaryView(sample: currentThermalSample, history: currentThermalHistory, temperatureUnit: preferences.temperatureUnit, refreshInterval: preferences.refreshInterval)
                        }
                    }

                    if preferences.isCategoryEnabled(.fan) {
                        instrumentRow(
                            category: .fan,
                            title: "Fans",
                            verdict: VerdictEvaluator.evaluateFan(currentFanSample)
                        ) {
                            FanSummaryView(sample: currentFanSample, history: currentFanHistory, refreshInterval: preferences.refreshInterval)
                        }
                    }

                    if preferences.isCategoryEnabled(.network) {
                        instrumentRow(
                            category: .network,
                            title: "Network",
                            verdict: VerdictEvaluator.evaluateNetwork(currentNetworkSample, unit: preferences.networkUnit, standard: preferences.byteUnitStandard)
                        ) {
                            NetworkSummaryView(sample: currentNetworkSample, history: currentNetworkHistory, networkUnit: preferences.networkUnit, byteStandard: preferences.byteUnitStandard, refreshInterval: preferences.refreshInterval)
                        }
                    }

                    if preferences.isCategoryEnabled(.disk) {
                        instrumentRow(
                            category: .disk,
                            title: "Disk",
                            verdict: VerdictEvaluator.evaluateDisk(currentDiskSample, standard: preferences.byteUnitStandard),
                            shortValue: currentDiskSample?.bootVolume?.usedFraction.map { "\(PopoverFormat.percent($0 * 100)) used" }
                        ) {
                            DiskSummaryView(sample: currentDiskSample, history: currentDiskHistory, byteStandard: preferences.byteUnitStandard, refreshInterval: preferences.refreshInterval)
                        }
                    }

                    if preferences.isCategoryEnabled(.power) {
                        instrumentRow(
                            category: .power,
                            title: "Power",
                            verdict: VerdictEvaluator.evaluatePower(currentPowerSample)
                        ) {
                            PowerSummaryView(sample: currentPowerSample, history: currentPowerHistory, refreshInterval: preferences.refreshInterval)
                        }
                    }
                }
            }
            .frame(maxHeight: 520)

            Divider()

            PopoverFooter(coordinator: coordinator, preferences: preferences, showsQuit: true)
        }
        .padding(PopoverMetrics.padding)
        .frame(width: PopoverMetrics.width)
        .onAppear {
            if !coordinator.isRunning && !preferences.isSamplingPaused && overrideCPUSample == nil && overrideMemorySample == nil && overrideGPUSample == nil && overrideNetworkSample == nil && overrideDiskSample == nil && overridePowerSample == nil && overrideThermalSample == nil && overrideFanSample == nil {
                coordinator.start()
            }
        }
    }

    // MARK: - Header

    /// The most serious verdict among enabled categories that have a reading.
    private var worstVerdict: (title: String, verdict: MetricVerdict)? {
        var verdicts: [(category: MetricCategory, verdict: MetricVerdict)] = []
        if let sample = currentCPUSample { verdicts.append((.cpu, VerdictEvaluator.evaluateCPU(sample))) }
        if let sample = currentMemorySample { verdicts.append((.memory, VerdictEvaluator.evaluateMemory(sample))) }
        if let sample = currentGPUSample { verdicts.append((.gpu, VerdictEvaluator.evaluateGPU(sample))) }
        if let sample = currentThermalSample { verdicts.append((.thermal, VerdictEvaluator.evaluateThermal(sample))) }
        if let sample = currentFanSample { verdicts.append((.fan, VerdictEvaluator.evaluateFan(sample))) }
        if let sample = currentNetworkSample { verdicts.append((.network, VerdictEvaluator.evaluateNetwork(sample))) }
        if let sample = currentDiskSample { verdicts.append((.disk, VerdictEvaluator.evaluateDisk(sample))) }
        if let sample = currentPowerSample { verdicts.append((.power, VerdictEvaluator.evaluatePower(sample))) }

        let severity = StatusLevel.allCases
        return verdicts
            .filter { preferences.isCategoryEnabled($0.category) }
            .max { (severity.firstIndex(of: $0.verdict.level) ?? 0) < (severity.firstIndex(of: $1.verdict.level) ?? 0) }
            .map { (title: $0.category.popoverTitle, verdict: $0.verdict) }
    }

    private var headline: String {
        if preferences.isSamplingPaused { return "Live updates are stopped" }
        guard let worst = worstVerdict else { return "Taking the first readings…" }
        switch worst.verdict.level {
        case .warning, .critical: return "\(worst.title): \(worst.verdict.dadSentence)"
        case .fine, .elevated: return "Everything looks normal"
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "gauge.medium")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.accentColor)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.15)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("iStats")
                    .font(PopoverFont.title)
                    .foregroundColor(.primary)
                    .accessibilityAddTraits(.isHeader)
                Text(headline)
                    .font(PopoverFont.row)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Instrument Cluster Row

    private func hasReading(_ category: MetricCategory) -> Bool {
        switch category {
        case .cpu: return currentCPUSample != nil
        case .memory: return currentMemorySample != nil
        case .gpu: return currentGPUSample != nil
        case .thermal: return currentThermalSample != nil
        case .fan: return currentFanSample != nil
        case .network: return currentNetworkSample != nil
        case .disk: return currentDiskSample != nil
        case .power: return currentPowerSample != nil
        }
    }

    /// Without a reading, a row says so instead of showing a green "Ready".
    private func rowState(_ category: MetricCategory, verdict: MetricVerdict) -> PopoverState {
        if hasReading(category) { return .live(verdict) }
        if preferences.isSamplingPaused { return .paused }
        if let reason = coordinator.categoryAvailability[category]?.unavailableReason {
            return .unavailable(reason: reason)
        }
        return .waiting
    }

    private func instrumentRow<DetailContent: View>(
        category: MetricCategory,
        title: String,
        verdict: MetricVerdict,
        shortValue: String? = nil,
        @ViewBuilder detailContent: @escaping () -> DetailContent
    ) -> some View {
        let isExpanded = expandedCategory == category
        let state = rowState(category, verdict: verdict)
        let value = hasReading(category) ? (shortValue ?? verdict.primaryValue) : "—"

        return VStack(spacing: 6) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    expandedCategory = isExpanded ? nil : category
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: category.popoverIconName)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(category.accentColor)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(category.accentColor.opacity(0.15)))

                    Text(title)
                        .font(PopoverFont.section)
                        .foregroundColor(.primary)
                        .frame(width: 52, alignment: .leading)

                    PopoverStatusBadge(state: state)

                    Spacer(minLength: 4)

                    Text(value)
                        .font(PopoverFont.rowValue)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 10)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(isExpanded || hoveredCategory == category ? 0.08 : 0.04))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovering in
                if isHovering {
                    hoveredCategory = category
                } else if hoveredCategory == category {
                    hoveredCategory = nil
                }
            }
            .accessibilityLabel(category.popoverTitle)
            .accessibilityValue("\(value), \(state.badgeText), \(isExpanded ? "expanded" : "collapsed")")

            if isExpanded {
                if case .unavailable(let reason) = state {
                    PopoverEmptyState(
                        systemName: category.popoverIconName,
                        title: "\(category.popoverTitle) not available",
                        message: reason
                    )
                } else {
                    detailContent()
                        .padding(.bottom, 4)
                        .transition(.opacity)
                }
            }
        }
    }
}
