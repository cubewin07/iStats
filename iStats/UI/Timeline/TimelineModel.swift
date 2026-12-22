import SwiftUI
import Combine
import iStatsCore

/// Everything the popover draws, rebuilt once per batch of readings. Moving the playhead only reads it.
@MainActor
final class TimelineModel: ObservableObject {
    struct Snapshot {
        var now = Date()
        var range: TimelineRange = .hour
        var lanes: [LaneModel] = []
        var verdict: HealthVerdict = .allGood
        /// One line under a calm verdict.
        var calmDetail = ""
        /// Bars that contain an event worth a tick.
        var eventBars: Set<Int> = []
    }

    @Published private(set) var snapshot = Snapshot()
    /// The bar being looked at; `nil` is now.
    @Published var playhead: Int?

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private var lastNotable: (minute: Int, text: String?)?
    private var cancellable: AnyCancellable?

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.coordinator = coordinator
        self.preferences = preferences
        rebuild()
        cancellable = coordinator.objectWillChange
            .merge(with: preferences.objectWillChange)
            // One batch of readings publishes many changes; they become one redraw.
            .debounce(for: .milliseconds(80), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }
    }

    var hasBattery: Bool { coordinator.latestPower?.value.hasBattery ?? true }

    func rebuild(now: Date = Date()) {
        let range = preferences.timelineRange
        let categories = LaneModel.categories(
            enabled: preferences.enabledCategories,
            hasBattery: hasBattery,
            hasSystemPower: coordinator.latestPower?.value.powerDrawWatts != nil
        )
        var next = Snapshot(now: now, range: range)
        next.lanes = categories.map {
            LaneModel.make(category: $0, store: coordinator.store, range: range, hasBattery: hasBattery, now: now)
        }

        let raw = HealthVerdict.make(
            statuses: categories.map { ($0, LaneReadout.status(for: $0, coordinator: coordinator)) },
            topApp: topAppText,
            isPaused: coordinator.isSamplingPaused
        )
        next.verdict = VerdictGate.filter(raw, store: coordinator.store, now: now)
        if !coordinator.isSamplingPaused, next.lanes.allSatisfy({ $0.bars.allSatisfy { $0 == nil } }) {
            // Nothing has been read yet, so nothing can be called fine.
            next.verdict = HealthVerdict(title: "Starting up", detail: "Waiting for the first reading", status: .fine, category: nil)
        }
        next.calmDetail = calmDetail(categories: categories, now: now)

        let start = range.interval(ofBar: 0, now: now).lowerBound
        for event in coordinator.eventLog.events(in: start..<range.end(now: now), includingApps: range != .day) {
            next.eventBars.insert(Int(event.timestamp.timeIntervalSince(start) / range.barDuration))
        }
        snapshot = next
    }

    // MARK: - The moment being looked at

    var interval: Range<Date>? {
        playhead.map { snapshot.range.interval(ofBar: $0, now: snapshot.now) }
    }

    func summary(focus: MetricCategory?) -> MomentSummary {
        guard let playhead, let interval else {
            let verdict = snapshot.verdict
            return MomentSummary(title: verdict.title, detail: verdict.detail ?? snapshot.calmDetail, status: verdict.status)
        }
        // A bar that is still filling up is now, not a moment ago.
        let isCurrent = playhead == TimelineRange.barCount - 1
        let busiest = snapshot.lanes
            .filter { ($0.bars[playhead]?.status ?? .fine) >= .warning }
            .max { ($0.bars[playhead]?.status ?? .fine) < ($1.bars[playhead]?.status ?? .fine) }
        return MomentSummary.past(
            title: isCurrent ? "Just now" : MomentSummary.ago(snapshot.now.timeIntervalSince(interval.lowerBound)),
            lanes: snapshot.lanes,
            bar: playhead,
            apps: coordinator.appHistory.busiest(in: interval, for: busiest?.category ?? .cpu),
            events: coordinator.eventLog.events(in: interval, includingApps: snapshot.range != .day)
        )
    }

    /// Apps for a lane at the playhead. Live values come from the faster on-demand sampler.
    func apps(for category: MetricCategory?) -> [AppUse] {
        if let interval {
            return coordinator.appHistory.busiest(in: interval, for: category)?.apps(for: category) ?? []
        }
        return liveMoment?.apps(for: category) ?? []
    }

    private var liveMoment: AppMoment? {
        coordinator.latestProcesses.map {
            AppMoment(sample: $0.value, coreCount: ProcessInfo.processInfo.processorCount, timestamp: $0.timestamp)
        }
    }

    func movePlayhead(by offset: Int) {
        let last = TimelineRange.barCount - 1
        guard let playhead else {
            if offset < 0 { self.playhead = last + offset }
            return
        }
        let target = playhead + offset
        self.playhead = target > last ? nil : max(0, target)
    }

    // MARK: - Wording

    private func topAppText(for category: MetricCategory) -> String? {
        guard let app = liveMoment?.apps(for: category).first else { return nil }
        switch category {
        case .cpu, .gpu, .memory:
            return "\(app.name) is using \(LaneReadout.appValue(app.value, category: category, preferences: preferences))"
        case .thermal:
            return "\(app.name) is the busiest app"
        default:
            return nil
        }
    }

    private func calmDetail(categories: [MetricCategory], now: Date) -> String {
        let minute = Int(now.timeIntervalSince1970 / 60)
        if lastNotable?.minute != minute {
            lastNotable = (minute, MomentSummary.lastNotable(store: coordinator.store, categories: categories, history: coordinator.appHistory, now: now))
        }
        if let text = lastNotable?.text { return text }
        let first = ScalarSeriesKey.allCases
            .compactMap { coordinator.store.longHistory(for: $0, duration: 86_400, bucketWidth: 60, referenceDate: now).first?.timestamp }
            .min()
        guard let first else { return "Waiting for the first reading" }
        if now.timeIntervalSince1970 - first > 23.5 * 3600 { return "Nothing unusual in the last 24 hours" }
        return "Nothing unusual since \(Date(timeIntervalSince1970: first - 30).formatted(date: .omitted, time: .shortened))"
    }
}
