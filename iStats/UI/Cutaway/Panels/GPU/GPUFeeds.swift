import Combine
import SwiftUI
import iStatsCore

/// Follows the readings of the graphics chip for the picture.
@MainActor
final class GPUFeed: ObservableObject {
    @Published private(set) var reading: GPUReading?

    private let coordinator: MetricsCoordinator
    private var latest: Sample<GPUSample>?
    private var unit: Units.TemperatureUnit
    private var subscriptions: Set<AnyCancellable> = []
    private var isSeen = true

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        unit = preferences.temperatureUnit
        coordinator.$latestGPU.sink { [weak self] in
            self?.latest = $0
            self?.update()
        }.store(in: &subscriptions)
        preferences.$temperatureUnit.sink { [weak self] in
            self?.unit = $0
            self?.update()
        }.store(in: &subscriptions)
    }

    /// While nobody can see the panel it keeps its last picture, and catches up at once afterwards.
    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
    }

    private func update() {
        guard isSeen, let latest else { return }
        let next = GPUReading(sample: latest, history: coordinator.gpuHistory, unit: unit)
        if next != reading { reading = next }
    }
}

/// The apps that used the graphics chip most in the last minute. Their numbers are those of the app table.
struct GPUMinute: Equatable {
    struct Row: Equatable, Identifiable {
        /// `AppUsage.id`.
        let id: String
        let name: String
        let path: String?
        let isSystem: Bool
        let value: Double
        /// Oldest first, with a value that is not a number wherever nothing was recorded for a while.
        let points: [ChartPoint]

        var text: String { AppText.value(value, of: .graphics) }
    }

    /// At most three, largest first.
    let rows: [Row]
    /// One scale for all, so that a small app looks small.
    let maximum: Double
    let end: TimeInterval
    /// The chip worked, but macOS names no app for most of it.
    let isMostlyUnnamed: Bool

    static let longestGap = HistorySeries.longestGap

    /// - Parameter load: Of the whole chip over the same minute, in percent.
    init?(_ stack: AppStack, ranking: inout AppRanking, apps: [AppUsage], interval: TimeInterval, load: Double? = nil) {
        guard let last = stack.moments.last else { return nil }
        let running = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let gaps = HistorySeries.breaks(in: stack.moments.map { ChartPoint(timestamp: $0.timestamp, value: 0) }, interval: interval)
            .map { ChartPoint(timestamp: $0, value: .nan) }
        let found = stack.layers.enumerated().map { index, layer -> Row in
            let app = running[layer.id]
            return Row(
                id: layer.id, name: layer.name, path: app?.appPath, isSystem: app?.owner == .system, value: last.values[index],
                points: (stack.moments.map { ChartPoint(timestamp: $0.timestamp, value: $0.values[index]) } + gaps).sorted { $0.timestamp < $1.timestamp })
        }
        rows = ranking.order(found.map { ($0.id, $0.value) }, at: last.timestamp).compactMap { id in found.first { $0.id == id } }
        end = last.timestamp
        let minute = stack.moments.filter { $0.timestamp >= last.timestamp - 60 }, named = minute.reduce(0) { $0 + $1.total } / Double(max(1, minute.count))
        isMostlyUnnamed = load.map { $0 >= 5 && named < $0 * 0.4 } ?? false
        // An app that uses next to nothing stays near the bottom.
        maximum = max(5, (stack.moments.filter { $0.timestamp >= last.timestamp - 60 }.flatMap(\.values).max() ?? 0) * 1.18)
    }

    // A gap is not equal to itself, so the times decide there.
    static func == (a: Self, b: Self) -> Bool {
        a.end == b.end && a.maximum == b.maximum && a.isMostlyUnnamed == b.isMostlyUnnamed && a.rows.count == b.rows.count && zip(a.rows, b.rows).allSatisfy { a, b in
            a.id == b.id && a.name == b.name && a.path == b.path && a.value == b.value && a.points.count == b.points.count
                && zip(a.points, b.points).allSatisfy { $0.timestamp == $1.timestamp && ($0.value == $1.value || $0.value.isNaN && $1.value.isNaN) }
        }
    }
}

/// The graphics memory, and whether macOS says how busy the chip is.
struct GPUChipReading: Equatable {
    /// "2.1 of 27 GB", as in the picture. Nil if macOS does not say.
    let memory: String?
    /// From 0 to 1. Nil if the most it may use is not known.
    let share: Double?
    let hasLoad: Bool

    init(_ sample: GPUSample) {
        memory = sample.memoryUsed.map { GPUReading.memory($0, of: sample.recommendedMaxMemory) }
        share = sample.memoryUsed.flatMap { used in
            sample.recommendedMaxMemory.flatMap { $0 > 0 ? min(1, Double(used) / Double($0)) : nil }
        }
        hasLoad = sample.utilization?.isFinite == true
    }
}

@MainActor
final class GPUNowFeed: ObservableObject {
    @Published private(set) var minute: GPUMinute?
    @Published private(set) var chip: GPUChipReading?

    private let coordinator: MetricsCoordinator
    private var tones = AppTones()
    private var ranking = AppRanking()
    private var processes: Sample<ProcessSample>?
    private var latest: Sample<GPUSample>?
    private var subscriptions: Set<AnyCancellable> = []
    private var isSeen = true

    init(coordinator: MetricsCoordinator) {
        self.coordinator = coordinator
        coordinator.$latestGPU.sink { [weak self] in
            self?.latest = $0
            self?.updateChip()
        }.store(in: &subscriptions)
        coordinator.$latestProcesses.sink { [weak self] in
            self?.processes = $0
            self?.updateApps()
        }.store(in: &subscriptions)
    }

    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        updateChip()
        updateApps()
    }

    private func updateChip() {
        guard isSeen, let latest else { return }
        let next = GPUChipReading(latest.value)
        if next != chip { chip = next }
    }

    private func updateApps() {
        guard isSeen, let processes else { return }
        let stack = AppStack.make(
            history: coordinator.appHistory, reading: .graphics, span: .minute, leadIn: 30, tones: &tones, at: processes.timestamp)
        let loads = coordinator.gpuHistory.filter { processes.timestamp.timeIntervalSince($0.timestamp) <= 60 }.compactMap(\.value.utilization).filter(\.isFinite)
        let load = loads.isEmpty ? nil : loads.reduce(0, +) / Double(loads.count)
        let next = stack.flatMap {
            GPUMinute($0, ranking: &ranking, apps: processes.value.apps, interval: MetricsCoordinator.defaultProcessIntervals.panelOpen, load: load)
        }
        if next != minute { minute = next }
    }
}

/// Everything on Details. What macOS does not report has no row.
struct GPUDetailsReading: Equatable {
    struct Row: Equatable {
        let name: String
        let value: String
        /// What its button copies.
        var copies: String?
    }

    let engines: [Row]
    let device: [Row]

    init(_ gpu: GPUSample) {
        func percent(_ value: Double?) -> String? { value.flatMap { $0.isFinite ? ChipReading.whole($0) + "%" : nil } }
        let load = percent(gpu.utilization)
        engines = [("Whole chip", load), ("Renderer", percent(gpu.rendererUtilization)), ("Tiler", percent(gpu.tilerUtilization))].compactMap { name, value in
            // Without any reading of the load the rows stay and wait for it, as on the board `A-GPU-Missing`.
            (value ?? (load == nil ? "—" : nil)).map { Row(name: name, value: $0) }
        }
        var device: [Row] = []
        func add(_ name: String, _ value: String?, copies: String? = nil) {
            if let value, !value.isEmpty { device.append(Row(name: name, value: value, copies: copies)) }
        }
        add("Metal device", gpu.deviceName, copies: gpu.deviceName)
        add("Cores", gpu.coreCount.flatMap { $0 > 0 ? "\($0)" : nil })
        add("Memory", gpu.isUnifiedMemory.map { $0 ? "Unified" : "Its own" })
        add("Metal version", gpu.metalFeatureSet)
        add("Ray tracing", gpu.supportsRaytracing.map { $0 ? "Supported" : "Not supported" })
        let displays = gpu.displayDescriptions ?? []
        add("Displays", displays.isEmpty ? gpu.displayCount.map { "\($0)" } : displays.map(Self.name(ofDisplay:)).joined(separator: ", "),
            copies: displays.isEmpty ? nil : displays.joined(separator: ", "))
        add("Driver resets", gpu.recoveryCount.map { $0 == 0 ? "None" : "\($0)" })
        self.device = device
    }

    /// "Studio Display" from "Studio Display (2560×1440 @ 60Hz)".
    static func name(ofDisplay description: String) -> String {
        description.range(of: " (", options: .backwards).map { String(description[..<$0.lowerBound]) } ?? description
    }
}

@MainActor
final class GPUDetailsFeed: ObservableObject {
    @Published private(set) var reading: GPUDetailsReading?

    private var latest: Sample<GPUSample>?
    private var subscription: AnyCancellable?
    private var isSeen = true

    init(coordinator: MetricsCoordinator) {
        subscription = coordinator.$latestGPU.sink { [weak self] in
            self?.latest = $0
            self?.update()
        }
    }

    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
    }

    private func update() {
        guard isSeen, let latest else { return }
        let next = GPUDetailsReading(latest.value)
        if next != reading { reading = next }
    }
}
