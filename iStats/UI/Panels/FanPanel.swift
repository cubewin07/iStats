import SwiftUI
import AppKit
import iStatsCore

/// Dedicated Fans Instrument Panel (Task 8.5.8e / B8, B13, B14 / ADR 0004, ADR 0010).
/// Features the RPM-locked 28×28 pt `TurbineView`, horizontal Min–Max RPM Range Bar,
/// a dedicated Fan Hardware Table on Details, and a calm passive-cooling state on fanless Macs.
public struct FanPanel: View {
    public let initialTab: PopoverTab
    public let rememberLastTab: Bool
    public let focusSource: MetricSource?

    @ObservedObject public var coordinator: MetricsCoordinator
    @ObservedObject public var preferences: PreferencesStore

    @State private var selectedTab: PopoverTab
    @StateObject private var memoCache = MemoCache()

    private static let supportedTabs: [PopoverTab] = [.overview, .detail, .history]

    private final class MemoCache: ObservableObject {
        struct Key: Equatable {
            let timestamp: Date?
            let sample: FanSample?
            let isFanless: Bool
            let refreshInterval: TimeInterval
        }

        var key: Key?
        var glance: PanelGlance?
    }

    public init(
        initialTab: PopoverTab = .overview,
        rememberLastTab: Bool = true,
        focusSource: MetricSource? = nil,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) {
        self.initialTab = initialTab
        self.rememberLastTab = rememberLastTab
        self.focusSource = focusSource
        self.coordinator = coordinator
        self.preferences = preferences
        let resolved = Self.supportedTabs.contains(initialTab) ? initialTab : .overview
        self._selectedTab = State(initialValue: resolved)
    }

    private var latestSample: Sample<FanSample>? {
        coordinator.latestFan
    }

    private var sample: FanSample? {
        latestSample?.value
    }

    private var isFanless: Bool {
        sample?.isFanless == true || (sample != nil && sample!.fans.isEmpty)
    }

    public var body: some View {
        let glance = memoizedGlance(for: latestSample)
        let status = sample.map(StatusThresholds.fan(sample:)) ?? .fine
        let availability = coordinator.categoryAvailability[.fan]
        let isLoading = (availability == nil && !coordinator.isSamplingPaused)

        PanelScaffold(
            chrome: PanelChrome(
                category: .fan,
                status: status,
                ribbon: FanPanelCopy.ribbon(for: status),
                availability: availability,
                isLoading: isLoading,
                isPaused: coordinator.isSamplingPaused,
                isAutoPausedByLowPowerMode: coordinator.isAutoPausedByLowPowerMode,
                isLowPowerModeActive: coordinator.isLowPowerModeActive,
                isPinned: PanelController.shared.isPinned(for: .fan),
                hasBattery: coordinator.latestPower?.value.hasBattery ?? true,
                footerFact: coordinator.footerFact(for: .fan, on: selectedTab, preferences: preferences),
                enabledCategories: preferences.enabledCategories,
                alerts: coordinator.alertLog.visible,
                onTogglePause: {
                    coordinator.toggleSamplingPaused()
                },
                onDismissAlert: { coordinator.dismissAlert($0) },
                onPinToggle: {
                    PanelController.shared.togglePin(for: .fan)
                }
            ),
            glance: glance,
            pages: Self.supportedTabs,
            selection: $selectedTab
        ) { tab in
            switch tab {
            case .overview:
                nowPage(sample: sample)
            case .detail:
                detailsPage(sample: sample)
            case .history:
                HistoryPage(category: .fan, coordinator: coordinator, preferences: preferences)
            case .apps, .health, .charger:
                EmptyView() // Only in the Cutaway panels.
            }
        }
        .onChange(of: selectedTab) { newTab in
            if rememberLastTab {
                preferences.setLastSelectedTab(newTab, for: .fan)
            }
        }
        .onAppear { coordinator.startProcessDemand() }
        .onDisappear { coordinator.stopProcessDemand() }
    }

    // MARK: - Glance Derivation (B8 + B14)

    private func memoizedGlance(for latest: Sample<FanSample>?) -> PanelGlance {
        let key = MemoCache.Key(
            timestamp: latest?.timestamp,
            sample: latest?.value,
            isFanless: isFanless,
            refreshInterval: preferences.refreshInterval
        )
        if memoCache.key == key, let cached = memoCache.glance {
            return cached
        }
        let derived = deriveGlance(latest: latest)
        memoCache.key = key
        memoCache.glance = derived
        return derived
    }

    internal func deriveGlance(latest: Sample<FanSample>?) -> PanelGlance {
        let currentSample = latest?.value
        let maxRPM = currentSample?.fans.map(\.rpm).max()
        let headline = PanelHeadline.fan(sample: currentSample)

        let refDate = latest?.timestamp ?? Date()
        let rpmPoints = coordinator.timedScalarHistory(
            for: .fanMaxRPM,
            duration: 60,
            referenceDate: refDate
        )

        let minFanFloor = currentSample?.fans.compactMap(\.minRPM).min().map(Double.init)
        let minRPMForInsight = minFanFloor ?? 1200.0
        let maxSpecRPM = Double(currentSample?.fans.compactMap(\.maxRPM).max() ?? 6000)

        let insight = isFanless
            ? nil
            : InsightEngine.insights(
                series: rpmPoints.map(\.value),
                interval: preferences.refreshInterval,
                unit: .rpm,
                thresholds: .fanRPM(minRPM: minRPMForInsight, maxRPM: maxSpecRPM),
                history: coordinator.timedScalarHistory(for: .fanMaxRPM, duration: InsightEngine.historyDuration, referenceDate: refDate)
            ).first?.text

        let chartMode: LiveChartMode? = isFanless ? nil : .single(
            points: rpmPoints,
            color: CategoryPalette.tint(for: .fan),
            deepColor: CategoryPalette.tintDeep(for: .fan),
            domainFloor: minFanFloor
        )

        return PanelGlance(
            value: isFanless ? nil : maxRPM.map(Double.init),
            formattedValue: isFanless ? "Passive" : (maxRPM == nil ? "—" : nil),
            format: "%.0f",
            unit: isFanless || maxRPM == nil ? "" : "RPM",
            headline: headline,
            insight: insight,
            chartMode: chartMode,
            chartHeight: Instrument.Size.chartHeightStandard,
            visual: isFanless ? nil : currentSample.map { sample in
                .fans(sample.fans.enumerated().map { CategoryVisual.Fan($0.element, index: $0.offset) })
            },
            scrubFormat: { Units.formatRPM(Int(round($0))) }
        )
    }

    // MARK: - Now Page (heat and load behind the fan speed)

    @ViewBuilder
    private func nowPage(sample: FanSample?) -> some View {
        if isFanless {
            fanlessModule
        } else if let s = sample, !s.fans.isEmpty {
            VStack(alignment: .leading, spacing: Instrument.Space.sectionGap) {
                // Each fan's speed sits under its dial. Below is what the fans are reacting to.
                let heat = (coordinator.latestThermal?.value).map {
                    TemperaturePageContent.rankedSources(sample: $0, hasBattery: false).filter { $0.source != .ssd }
                } ?? []
                if !heat.isEmpty {
                    Section(FanPanelCopy.nowSectionTitle) {
                        ThermalSourceRows(
                            sources: heat, unit: preferences.temperatureUnit
                        )
                    }
                }
                TopConsumersModule(
                    criterion: .cpu, processes: coordinator.latestProcesses?.value.topCPU, title: "Busiest Apps", limit: 3, tintCategory: .fan
                )
            }
        } else {
            InsetEmptyState(
                systemImage: CategoryIdentity(.fan).liveSymbol(LiveSymbolState(isFanless: true)),
                title: "No Fan Telemetry",
                reason: "Fan speed readings are currently unavailable."
            )
        }
    }

    // MARK: - Details Page (hardware table, control shown once)

    @ViewBuilder
    private func detailsPage(sample: FanSample?) -> some View {
        if isFanless {
            fanlessModule
        } else if let s = sample, !s.fans.isEmpty {
            VStack(alignment: .leading, spacing: Instrument.Space.sectionGap) {
                Section(FanPanelCopy.detailsSectionTitle) {
                    VStack(spacing: Instrument.Space.m) {
                        ForEach(Array(s.fans.enumerated()), id: \.offset) { index, fan in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(fanTitle(fan, index: index))
                                    .font(Instrument.Typography.body)
                                    .fontWeight(.medium)
                                    .padding(.bottom, Instrument.Space.xs)
                                fanHardwareRows(fan: fan)
                            }
                            .padding(.bottom, index < s.fans.count - 1 ? Instrument.Space.xs : 0)
                            .overlay(alignment: .bottom) {
                                if index < s.fans.count - 1 {
                                    Rectangle()
                                        .fill(Instrument.Surface.hairline)
                                        .frame(height: 0.5)
                                }
                            }
                        }

                        MetricRow(
                            label: "Control",
                            valueText: FanControlPolicy.statusLabel,
                            isCopyable: false,
                            showHairline: false
                        )
                    }
                }

                Text(FanPanelCopy.footnote)
                    .font(Instrument.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            InsetEmptyState(
                systemImage: CategoryIdentity(.fan).liveSymbol(LiveSymbolState(isFanless: true)),
                title: "No Cooling Hardware Data",
                reason: "Fan hardware bounds are currently unavailable."
            )
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var fanlessModule: some View {
        Section(FanPanelCopy.fanlessSectionTitle) {
            InsetEmptyState(
                systemImage: CategoryIdentity(.fan).liveSymbol(LiveSymbolState(isFanless: true)),
                title: FanPanelCopy.fanlessTitle,
                reason: FanPanelCopy.fanlessReason
            ) {
                Button("Open Temperature") {
                    PanelController.shared.swapToCategory(.thermal)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private func fanHardwareRows(fan: FanReading) -> some View {
        VStack(spacing: 0) {
            MetricRow(
                label: "Min RPM",
                valueText: fan.minRPM.map { Units.formatRPM($0) } ?? "Unavailable",
                glossaryKey: .fanRpmRange,
                isCopyable: false,
                showHairline: true
            )
            MetricRow(
                label: "Max RPM",
                valueText: fan.maxRPM.map { Units.formatRPM($0) } ?? "Unavailable",
                isCopyable: false,
                showHairline: false
            )
        }
    }

    private func fanTitle(_ fan: FanReading, index: Int) -> String {
        fan.name.isEmpty ? "Fan \(index + 1)" : fan.name
    }
}

/// User-facing Fans copy. Kept separate so tests can assert there is no internal doc
/// reference (ADR numbers) and no policy essay in the UI.
enum FanPanelCopy {
    static let nowSectionTitle = "Heat"
    static let detailsSectionTitle = "Fan Hardware"
    static let fanlessSectionTitle = "Cooling"
    static let fanlessTitle = "Fanless by design"
    static let fanlessReason = "This Mac cools passively. See Temperature for heat."
    static let footnote = "macOS manages fan speed automatically."

    static func ribbon(for status: StatusLevel) -> String? {
        switch status {
        case .critical: return "Fan speed is at its limit"
        case .warning: return "Fan speed is near its limit"
        case .elevated, .fine: return nil
        }
    }
}

#if DEBUG
struct FanPanel_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            FanPanel(
                initialTab: .overview,
                coordinator: .shared,
                preferences: .shared
            )
            .previewDisplayName("Active Fans — Now")

            FanPanel(
                initialTab: .detail,
                coordinator: .shared,
                preferences: .shared
            )
            .previewDisplayName("Active Fans — Details")

            FanPanel(
                initialTab: .history,
                coordinator: .shared,
                preferences: .shared
            )
            .previewDisplayName("Fan History")
        }
        .frame(width: Instrument.Size.panelWidth)
        .background(Instrument.Surface.panel)
    }
}
#endif
