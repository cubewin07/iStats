import AppKit
import iStatsCore

/// The single quiet menu bar item: a CPU trace while all is well, the problem's name when it is not.
@MainActor
struct QuietItem: Equatable {
    /// The category with the problem, which is also what a click opens.
    var problem: MetricCategory?
    var status: StatusLevel = .fine
    /// Empty while all is well.
    var title = ""
    var toolTip = "iStats: everything is fine"
    var trace = WidgetSeries()

    /// A calm item with sample readings, for previews.
    static let example = QuietItem(trace: WidgetSeries(primary: [12, 14, 11, 18, 34, 28, 16, 12, 13, 22, 41, 30, 18, 14, 12, 15]))

    static func make(coordinator: MetricsCoordinator, preferences: PreferencesStore, now: Date = Date()) -> QuietItem {
        let categories = LaneModel.categories(
            enabled: preferences.enabledCategories,
            hasBattery: coordinator.latestPower?.value.hasBattery ?? true,
            hasSystemPower: coordinator.latestPower?.value.powerDrawWatts != nil
        )
        let raw = HealthVerdict.make(
            statuses: categories.map { ($0, LaneReadout.status(for: $0, coordinator: coordinator)) },
            topApp: { _ in nil }
        )
        let verdict = VerdictGate.filter(raw, store: coordinator.store, now: now)
        guard verdict.status >= .warning, let category = verdict.category else {
            return QuietItem(trace: WidgetSeries.build(coordinator.cpuHistory, primary: { $0.totalUsage }))
        }
        return QuietItem(
            problem: category,
            status: verdict.status,
            title: LaneReadout.problemText(for: category, coordinator: coordinator, preferences: preferences),
            toolTip: verdict.title
        )
    }

    func image(appearance: MenuBarAppearance) -> NSImage {
        guard problem != nil else {
            return MenuBarIconRenderer.drawColoredSparkline(
                values: trace.primary,
                maxValue: 100,
                strokeColor: .labelColor,
                fillColor: NSColor.labelColor.withAlphaComponent(0.25),
                isTemplate: true
            )
        }
        let color = appearance == .monochrome ? NSColor.labelColor : CategoryPalette.statusNSColor(for: status)
        let dot = NSImage(size: NSSize(width: 10, height: 16), flipped: false) { bounds in
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.midX - 4, y: bounds.midY - 4, width: 8, height: 8)).fill()
            return true
        }
        dot.isTemplate = appearance == .monochrome
        return dot
    }
}
