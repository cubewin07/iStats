import SwiftUI
import AppKit
import Combine
import iStatsCore

// MARK: - Metric Feed

/// Where a popover gets the live readings of one category.
///
/// The publisher is scoped to a single category, so an open popover is not re-evaluated when
/// other categories update.
public struct MetricFeed<Value: Sendable & Equatable> {
    let category: MetricCategory
    let latest: @MainActor (MetricsCoordinator) -> Sample<Value>?
    let history: @MainActor (MetricsCoordinator) -> [Sample<Value>]
    let updates: @MainActor (MetricsCoordinator) -> AnyPublisher<Sample<Value>?, Never>
}

extension MetricFeed where Value == CPUSample {
    static var cpu: Self {
        Self(category: .cpu, latest: { $0.latestCPU }, history: { $0.cpuHistory },
             updates: { $0.$latestCPU.eraseToAnyPublisher() })
    }
}

extension MetricFeed where Value == MemorySample {
    static var memory: Self {
        Self(category: .memory, latest: { $0.latestMemory }, history: { $0.memoryHistory },
             updates: { $0.$latestMemory.eraseToAnyPublisher() })
    }
}

extension MetricFeed where Value == GPUSample {
    static var gpu: Self {
        Self(category: .gpu, latest: { $0.latestGPU }, history: { $0.gpuHistory },
             updates: { $0.$latestGPU.eraseToAnyPublisher() })
    }
}

extension MetricFeed where Value == ThermalSample {
    static var thermal: Self {
        Self(category: .thermal, latest: { $0.latestThermal }, history: { $0.thermalHistory },
             updates: { $0.$latestThermal.eraseToAnyPublisher() })
    }
}

extension MetricFeed where Value == FanSample {
    static var fan: Self {
        Self(category: .fan, latest: { $0.latestFan }, history: { $0.fanHistory },
             updates: { $0.$latestFan.eraseToAnyPublisher() })
    }
}

extension MetricFeed where Value == NetworkSample {
    static var network: Self {
        Self(category: .network, latest: { $0.latestNetwork }, history: { $0.networkHistory },
             updates: { $0.$latestNetwork.eraseToAnyPublisher() })
    }
}

extension MetricFeed where Value == DiskSample {
    static var disk: Self {
        Self(category: .disk, latest: { $0.latestDisk }, history: { $0.diskHistory },
             updates: { $0.$latestDisk.eraseToAnyPublisher() })
    }
}

extension MetricFeed where Value == PowerSample {
    static var power: Self {
        Self(category: .power, latest: { $0.latestPower }, history: { $0.powerHistory },
             updates: { $0.$latestPower.eraseToAnyPublisher() })
    }
}

// MARK: - Live Reading

/// What a popover's content is built from. It only exists when there is a real sample, so content
/// never has to invent placeholder numbers.
public struct LiveReading<Value: Sendable> {
    public let sample: Value
    public let history: [Sample<Value>]
    public let temperatureUnit: Units.TemperatureUnit
    public let networkUnit: Units.NetworkUnit
    public let byteStandard: Units.ByteUnitStandard
    public let interval: TimeInterval
}

// MARK: - Live Popover

/// The shared shell of every single-category popover: header, state handling, content, footer.
public struct LivePopover<Value: Sendable & Equatable, Content: View>: View {
    private let feed: MetricFeed<Value>
    private let title: String?
    private let coordinator: MetricsCoordinator
    @ObservedObject private var preferences: PreferencesStore
    private let overrideSample: Value?
    private let verdict: (LiveReading<Value>) -> MetricVerdict
    private let content: (LiveReading<Value>) -> Content
    private let updates: AnyPublisher<Sample<Value>?, Never>

    @State private var sample: Sample<Value>?
    @State private var history: [Sample<Value>]
    @State private var availability: Availability?

    public init(
        _ feed: MetricFeed<Value>,
        title: String? = nil,
        coordinator: MetricsCoordinator,
        preferences: PreferencesStore,
        sample overrideSample: Value? = nil,
        verdict: @escaping (LiveReading<Value>) -> MetricVerdict,
        @ViewBuilder content: @escaping (LiveReading<Value>) -> Content
    ) {
        self.feed = feed
        self.title = title
        self.coordinator = coordinator
        self.preferences = preferences
        self.overrideSample = overrideSample
        self.verdict = verdict
        self.content = content
        self.updates = feed.updates(coordinator)
        // Seeding from the coordinator lets the popover open at its final size.
        self._sample = State(initialValue: feed.latest(coordinator))
        self._history = State(initialValue: feed.history(coordinator))
        self._availability = State(initialValue: coordinator.categoryAvailability[feed.category])
    }

    private var reading: LiveReading<Value>? {
        guard let value = overrideSample ?? sample?.value else { return nil }
        return LiveReading(
            sample: value,
            history: history,
            temperatureUnit: preferences.temperatureUnit,
            networkUnit: preferences.networkUnit,
            byteStandard: preferences.byteUnitStandard,
            interval: preferences.refreshInterval
        )
    }

    private var state: PopoverState {
        PopoverState.resolve(
            isEnabled: overrideSample != nil || preferences.isCategoryEnabled(feed.category),
            isPaused: overrideSample == nil && preferences.isSamplingPaused,
            verdict: reading.map(verdict),
            unavailableReason: availability?.unavailableReason
        )
    }

    public var body: some View {
        let state = self.state
        let reading = self.reading

        VStack(alignment: .leading, spacing: PopoverMetrics.sectionSpacing) {
            PopoverHeaderView(category: feed.category, title: title, state: state)

            if state == .paused {
                SamplingPausedBanner(
                    isAutomatic: preferences.isAutoPausedByLowPowerMode,
                    resume: { coordinator.resumeSampling() }
                )
            }

            if state == .disabled {
                CategoryDisabledView(category: feed.category, preferences: preferences)
            } else if let reading = reading {
                content(reading)
                    .saturation(state == .paused ? 0.2 : 1.0)
            } else {
                placeholder(for: state)
            }

            Divider()

            PopoverFooter(coordinator: coordinator, preferences: preferences)
        }
        .padding(PopoverMetrics.padding)
        .frame(width: PopoverMetrics.width)
        .onReceive(updates) { newSample in
            sample = newSample
            history = feed.history(coordinator)
            availability = coordinator.categoryAvailability[feed.category]
        }
        .onAppear {
            if !coordinator.isRunning && !preferences.isSamplingPaused {
                coordinator.start()
            }
        }
    }

    @ViewBuilder
    private func placeholder(for state: PopoverState) -> some View {
        switch state {
        case .unavailable(let reason):
            PopoverEmptyState(
                systemName: feed.category.popoverIconName,
                title: "\(feed.category.popoverTitle) not available",
                message: reason
            )
        case .paused:
            PopoverEmptyState(
                systemName: feed.category.popoverIconName,
                title: "No reading yet",
                message: "Resume sampling to see live values."
            )
        case .waiting, .live, .disabled:
            PopoverEmptyState(
                systemName: feed.category.popoverIconName,
                title: "Waiting for the first reading",
                message: "This takes one refresh, about \(TrendMath.formatDuration(max(1, preferences.refreshInterval)))."
            )
        }
    }
}

// MARK: - Paused & Disabled States

/// Explains why values are frozen and offers the way out.
public struct SamplingPausedBanner: View {
    public let isAutomatic: Bool
    private let resume: () -> Void

    public init(isAutomatic: Bool, resume: @escaping () -> Void) {
        self.isAutomatic = isAutomatic
        self.resume = resume
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: isAutomatic ? "leaf.fill" : "pause.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(StatusLevel.warning.textColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(isAutomatic ? "Paused by Low Power Mode" : "Sampling is paused")
                    .font(PopoverFont.section)
                    .foregroundColor(.primary)
                Text("Values stay as they were until you resume.")
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 4)

            Button("Resume", action: resume)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityLabel("Resume sampling")
        }
        .padding(PopoverMetrics.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: PopoverMetrics.cardRadius)
                .fill(Color.orange.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: PopoverMetrics.cardRadius)
                .strokeBorder(Color.orange.opacity(0.30), lineWidth: 0.75)
        )
    }
}

/// Shown when the category is switched off, with a button to switch it back on.
private struct CategoryDisabledView: View {
    let category: MetricCategory
    let preferences: PreferencesStore

    var body: some View {
        VStack(spacing: 8) {
            PopoverEmptyState(
                systemName: category.popoverIconName,
                title: "\(category.popoverTitle) monitoring is off",
                message: "Turn it on to start collecting readings."
            )
            Button("Turn On \(category.popoverTitle) Monitoring") {
                preferences.setCategory(category, isEnabled: true)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Footer

/// The action row at the bottom of every popover.
public struct PopoverFooter: View {
    private let coordinator: MetricsCoordinator
    @ObservedObject private var preferences: PreferencesStore
    private let showsQuit: Bool

    public init(
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared,
        showsQuit: Bool = false
    ) {
        self.coordinator = coordinator
        self.preferences = preferences
        self.showsQuit = showsQuit
    }

    public var body: some View {
        HStack(spacing: 6) {
            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            } label: {
                Label("Activity Monitor", systemImage: "chart.line.uptrend.xyaxis")
            }
            .help("Open Activity Monitor")

            Spacer(minLength: 4)

            iconButton(
                preferences.isSamplingPaused ? "Resume Sampling" : "Pause Sampling",
                systemName: preferences.isSamplingPaused ? "play.fill" : "pause.fill"
            ) {
                coordinator.toggleSamplingPaused()
            }

            iconButton("Settings", systemName: "gearshape") {
                PreferencesWindowController.shared.showPreferences()
            }
            .keyboardShortcut(",", modifiers: .command)

            if showsQuit {
                iconButton("Quit iStats", systemName: "power") {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func iconButton(_ label: String, systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 16, height: 14)
        }
        .help(label)
        .accessibilityLabel(label)
    }
}
