import SwiftUI
import AppKit
import iStatsCore

// MARK: - Popover Factory

/// Maps a menu bar item to its popover (ADR 0007).
public enum ConfigPopoverFactory {
    /// The single list of popovers. It returns each view as its concrete type so that hosting
    /// controllers stay typed (`NSHostingController<CPUPopoverView>`).
    @MainActor
    private static func popover(
        category: MetricCategory,
        popoverStyle: PopoverStyle,
        coordinator: MetricsCoordinator,
        preferences: PreferencesStore
    ) -> any View {
        switch (category, popoverStyle) {
        // MARK: Thermal Custom Popovers
        case (.thermal, .thermalCPU):
            return ThermalCPUPopoverView(coordinator: coordinator, preferences: preferences)
        case (.thermal, .thermalGPU):
            return ThermalGPUPopoverView(coordinator: coordinator, preferences: preferences)
        case (.thermal, .thermalMemory):
            return ThermalMemoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.thermal, .thermalStorage):
            return ThermalStoragePopoverView(coordinator: coordinator, preferences: preferences)
        case (.thermal, .thermalBattery):
            return ThermalBatteryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.thermal, .thermalRing):
            return ThermalRingPopoverView(coordinator: coordinator, preferences: preferences)
        case (.thermal, .history):
            return ThermalHistoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.thermal, _):
            return ThermalPopoverView(coordinator: coordinator, preferences: preferences)

        // MARK: CPU Custom Popovers
        case (.cpu, .cpuUserSystem):
            return CPUUserSystemPopoverView(coordinator: coordinator, preferences: preferences)
        case (.cpu, .cpuCluster):
            return CPUClusterPopoverView(coordinator: coordinator, preferences: preferences)
        case (.cpu, .history):
            return CPUHistoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.cpu, _):
            return CPUPopoverView(coordinator: coordinator, preferences: preferences)

        // MARK: Memory Custom Popovers
        case (.memory, .memoryComposition):
            return MemoryCompositionPopoverView(coordinator: coordinator, preferences: preferences)
        case (.memory, .memoryAllocation):
            return MemoryAllocationPopoverView(coordinator: coordinator, preferences: preferences)
        case (.memory, .memoryPressure):
            return MemoryPressurePopoverView(coordinator: coordinator, preferences: preferences)
        case (.memory, .history):
            return MemoryHistoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.memory, _):
            return MemoryPopoverView(coordinator: coordinator, preferences: preferences)

        // MARK: GPU Custom Popovers
        case (.gpu, .gpuLoadRing):
            return GPULoadRingPopoverView(coordinator: coordinator, preferences: preferences)
        case (.gpu, .gpuEngine):
            return GPUEnginePopoverView(coordinator: coordinator, preferences: preferences)
        case (.gpu, .gpuDie):
            return GPUDiePopoverView(coordinator: coordinator, preferences: preferences)
        case (.gpu, .history):
            return GPUHistoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.gpu, _):
            return GPUPopoverView(coordinator: coordinator, preferences: preferences)

        // MARK: Fan Custom Popovers
        case (.fan, .fanDualRPM):
            return FanDualRPMPopoverView(coordinator: coordinator, preferences: preferences)
        case (.fan, .fanTachometer):
            return FanTachometerPopoverView(coordinator: coordinator, preferences: preferences)
        case (.fan, .fanBlades):
            return FanBladesPopoverView(coordinator: coordinator, preferences: preferences)
        case (.fan, .fanBars):
            return FanBarsPopoverView(coordinator: coordinator, preferences: preferences)
        case (.fan, .history):
            return FanHistoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.fan, _):
            return FanPopoverView(coordinator: coordinator, preferences: preferences)

        // MARK: Network Custom Popovers
        case (.network, .networkBars):
            return NetworkBarsPopoverView(coordinator: coordinator, preferences: preferences)
        case (.network, .networkDiagnostics):
            return NetworkDiagnosticsPopoverView(coordinator: coordinator, preferences: preferences)
        case (.network, .history):
            return NetworkDuplexHistoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.network, _):
            return NetworkPopoverView(coordinator: coordinator, preferences: preferences)

        // MARK: Disk Custom Popovers
        case (.disk, .diskStorageRing):
            return DiskStorageRingPopoverView(coordinator: coordinator, preferences: preferences)
        case (.disk, .diskStorageTanks):
            return DiskStorageTanksPopoverView(coordinator: coordinator, preferences: preferences)
        case (.disk, .diskActivityLEDs):
            return DiskActivityLEDsPopoverView(coordinator: coordinator, preferences: preferences)
        case (.disk, .history):
            return DiskHistoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.disk, _):
            return DiskPopoverView(coordinator: coordinator, preferences: preferences)

        // MARK: Power Custom Popovers
        case (.power, .powerBudget):
            return PowerBudgetIllustrationPopoverView(coordinator: coordinator, preferences: preferences)
        case (.power, .powerWattage):
            return PowerWattagePopoverView(coordinator: coordinator, preferences: preferences)
        case (.power, .powerChargeRing):
            return PowerChargeRingPopoverView(coordinator: coordinator, preferences: preferences)
        case (.power, .powerBar):
            return PowerBarPopoverView(coordinator: coordinator, preferences: preferences)
        case (.power, .history):
            return PowerHistoryPopoverView(coordinator: coordinator, preferences: preferences)
        case (.power, _):
            return PowerPopoverView(coordinator: coordinator, preferences: preferences)
        }
    }

    @MainActor
    public static func makePopoverView(
        category: MetricCategory,
        popoverStyle: PopoverStyle,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) -> some View {
        AnyView(
            popover(
                category: category,
                popoverStyle: popoverStyle,
                coordinator: coordinator,
                preferences: preferences
            )
        )
    }

    @MainActor
    public static func makePopoverView(
        config: MenuBarItemConfig,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) -> some View {
        let popover = config.popoverStyle
            ?? preferences.popoverStyle(for: config.category, widgetStyle: config.style)
            ?? PopoverStyle.defaultStyle(for: config.category, widgetStyle: config.style)
        return makePopoverView(
            category: config.category,
            popoverStyle: popover,
            coordinator: coordinator,
            preferences: preferences
        )
    }

    @MainActor
    public static func makeHostingController(
        category: MetricCategory,
        popoverStyle: PopoverStyle,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) -> NSViewController {
        func host<Content: View>(_ view: Content) -> NSViewController {
            NSHostingController(rootView: view)
        }
        return host(
            popover(
                category: category,
                popoverStyle: popoverStyle,
                coordinator: coordinator,
                preferences: preferences
            )
        )
    }

    @MainActor
    public static func makeHostingController(
        config: MenuBarItemConfig,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) -> NSViewController {
        let popover = config.popoverStyle
            ?? preferences.popoverStyle(for: config.category, widgetStyle: config.style)
            ?? PopoverStyle.defaultStyle(for: config.category, widgetStyle: config.style)
        return makeHostingController(
            category: config.category,
            popoverStyle: popover,
            coordinator: coordinator,
            preferences: preferences
        )
    }
}

// MARK: - Category Router

/// A backward-compatible popover view that routes to the dedicated popover for a specific `MetricCategory` (ADR 0007).
public struct CategoryDetailPopoverView: View {
    public let category: MetricCategory
    public let coordinator: MetricsCoordinator
    public let preferences: PreferencesStore

    // Optional sample overrides for previews / testing
    public let overrideCPUSample: CPUSample?
    public let overrideMemorySample: MemorySample?
    public let overrideGPUSample: GPUSample?
    public let overrideNetworkSample: NetworkSample?
    public let overrideDiskSample: DiskSample?
    public let overridePowerSample: PowerSample?
    public let overrideThermalSample: ThermalSample?
    public let overrideFanSample: FanSample?

    public init(
        category: MetricCategory,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared,
        cpuSample: CPUSample? = nil,
        memorySample: MemorySample? = nil,
        gpuSample: GPUSample? = nil,
        networkSample: NetworkSample? = nil,
        diskSample: DiskSample? = nil,
        powerSample: PowerSample? = nil,
        thermalSample: ThermalSample? = nil,
        fanSample: FanSample? = nil
    ) {
        self.category = category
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
    }

    @ViewBuilder
    public var body: some View {
        switch category {
        case .cpu:
            CPUPopoverView(
                coordinator: coordinator,
                preferences: preferences,
                sample: overrideCPUSample
            )
        case .memory:
            MemoryPopoverView(
                coordinator: coordinator,
                preferences: preferences,
                sample: overrideMemorySample
            )
        case .gpu:
            GPUPopoverView(
                coordinator: coordinator,
                preferences: preferences,
                sample: overrideGPUSample
            )
        case .thermal:
            ThermalPopoverView(
                coordinator: coordinator,
                preferences: preferences,
                sample: overrideThermalSample
            )
        case .fan:
            FanPopoverView(
                coordinator: coordinator,
                preferences: preferences,
                sample: overrideFanSample
            )
        case .network:
            NetworkPopoverView(
                coordinator: coordinator,
                preferences: preferences,
                sample: overrideNetworkSample
            )
        case .disk:
            DiskPopoverView(
                coordinator: coordinator,
                preferences: preferences,
                sample: overrideDiskSample
            )
        case .power:
            PowerPopoverView(
                coordinator: coordinator,
                preferences: preferences,
                sample: overridePowerSample
            )
        }
    }
}
