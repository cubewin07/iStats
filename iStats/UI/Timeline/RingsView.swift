import SwiftUI
import AppKit
import iStatsCore

/// The popover (ADR 0015): rings for the processor, memory and graphics, short rows for the rest.
/// Choosing a ring or a row opens that metric in the same window.
public struct RingsView: View {
    /// Not observed: `model` watches it and redraws once per batch of readings.
    private let coordinator: MetricsCoordinator
    @ObservedObject private var preferences: PreferencesStore
    @ObservedObject private var panelController = PanelController.shared
    @StateObject private var model: TimelineModel

    @State private var destination: PanelDestination
    @State private var showsDetails: Bool
    /// True after opening a metric by hand, so Esc closes it before the popover.
    @State private var hasDrilledIn = false
    @State private var isShowingGlossary = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        destination: PanelDestination = .overview,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) {
        self.init(destination: destination, coordinator: coordinator, preferences: preferences, playhead: nil)
    }

    /// `playhead` and `showsDetails` let tests render a past moment or the full specs.
    init(destination: PanelDestination, coordinator: MetricsCoordinator, preferences: PreferencesStore, playhead: Int?, showsDetails: Bool = false) {
        self.coordinator = coordinator
        self.preferences = preferences
        _destination = State(initialValue: destination.page)
        _showsDetails = State(initialValue: showsDetails)
        _model = StateObject(wrappedValue: {
            let model = TimelineModel(coordinator: coordinator, preferences: preferences)
            model.playhead = playhead
            return model
        }())
    }

    static let contentHeight: CGFloat = 378
    private static let ringSize: CGFloat = 176
    private static let ringWidth: CGFloat = 15

    private var lanes: [LaneModel] { model.snapshot.lanes }
    private var openLane: LaneModel? { lanes.first { $0.category == destination.category } }
    private var isPinned: Bool { panelController.isPinned(for: destination) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(height: 36)
            Group {
                if let openLane {
                    detail(openLane)
                } else if lanes.isEmpty {
                    Text("All metrics are turned off. Turn one on in Settings.")
                        .font(Instrument.Typography.headline)
                        .foregroundStyle(.secondary)
                        .padding(.top, Instrument.Space.xxl)
                } else {
                    home
                }
            }
            .padding(.top, Instrument.Space.m)
            .transition(.opacity)
            Spacer(minLength: 0)
        }
        // Every view has the same height, so opening a metric never moves the window.
        .frame(height: Self.contentHeight, alignment: .top)
        .padding(Instrument.Space.xl)
        .frame(width: Instrument.Size.panelWidth)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: PanelContentHeightKey.self, value: proxy.size.height)
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: .panelCommandReceived)) { notification in
            if let target = notification.userInfo?["destination"] as? PanelDestination, target.page != destination { return }
            if let command = notification.object as? PanelCommand { handle(command) }
        }
        .onChange(of: model.playhead) { _ in updateEscape() }
        .onChange(of: preferences.timelineRange) { _ in model.playhead = nil }
        .sheet(isPresented: $isShowingGlossary) {
            GlossarySheetView(
                destination: destination,
                enabledCategories: preferences.enabledCategories,
                hasBattery: model.hasBattery,
                onDismiss: { isShowingGlossary = false }
            )
        }
        .onAppear { coordinator.startProcessDemand() }
        .onDisappear { coordinator.stopProcessDemand() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 0) {
            if let openLane {
                Button { navigate(to: .overview) } label: {
                    HStack(spacing: Instrument.Space.s) {
                        Image(systemName: "chevron.left")
                            .font(Instrument.Typography.icon(Instrument.Icon.medium, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(title(openLane.category))
                            .font(Instrument.Typography.title)
                    }
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Back")
                .accessibilityLabel("\(title(openLane.category)), back to all metrics")
            } else {
                let summary = model.summary(focus: nil)
                VStack(alignment: .leading, spacing: 1) {
                    Text(summary.title)
                        .font(Instrument.Typography.headlineStrong)
                        .foregroundStyle(TraceColor.text(summary.status))
                        .accessibilityAddTraits(.isHeader)
                    Text(summary.detail)
                        .font(Instrument.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: Instrument.Space.m)
            if coordinator.isSamplingPaused {
                HeaderButton(systemImage: "play.fill", label: "Resume") { coordinator.toggleSamplingPaused() }
            }
            HeaderButton(systemImage: isPinned ? "pin.fill" : "pin", label: isPinned ? "Unpin" : "Keep on screen") {
                panelController.togglePin(for: destination)
            }
            menu
        }
    }

    private var menu: some View {
        Menu {
            let action = PanelQuickAction.menu(for: destination, hasBattery: model.hasBattery)
            Button(action.title) { PanelChromeActions.perform(action, destination: destination) }
            Button(coordinator.isSamplingPaused ? "Resume" : "Pause") { coordinator.toggleSamplingPaused() }
            Button("What do these mean?") { isShowingGlossary = true }
            Divider()
            Button("Settings…") { openSettings() }
                .keyboardShortcut(",", modifiers: .command)
            Button("Quit iStats") { PanelChromeActions.quitApp() }
                .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "ellipsis")
                .font(Instrument.Typography.icon(Instrument.Icon.medium, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 24, height: 24)
        .foregroundStyle(.secondary)
        .accessibilityLabel("More")
    }

    // MARK: - Home

    private var ringCategories: [MetricCategory] {
        [.cpu, .memory, .gpu].filter { category in lanes.contains { $0.category == category } }
    }

    private var home: some View {
        VStack(spacing: 0) {
            if !ringCategories.isEmpty {
                rings
                    .frame(maxWidth: .infinity)
                HStack(spacing: 0) {
                    ForEach(ringCategories, id: \.self) { ringLabel($0) }
                }
                .padding(.top, Instrument.Space.l)
                .padding(.bottom, Instrument.Space.l)
                Hairline()
            }
            VStack(spacing: 0) {
                ForEach(lanes.map(\.category).filter { !ringCategories.contains($0) && ($0 != .thermal || ringCategories.isEmpty) }, id: \.self) {
                    row($0)
                }
                busiestAppRow
            }
            .padding(.top, Instrument.Space.xs)
        }
    }

    private var rings: some View {
        ZStack {
            ForEach(Array(ringCategories.enumerated()), id: \.element) { index, category in
                Button { navigate(to: .category(category)) } label: {
                    Ring(
                        category: category,
                        fraction: LaneReadout.gauge(for: category, coordinator: coordinator),
                        status: LaneReadout.status(for: category, coordinator: coordinator),
                        lineWidth: Self.ringWidth
                    )
                }
                .buttonStyle(.plain)
                .help(title(category))
                .accessibilityHidden(true)
                .padding(CGFloat(index) * (Self.ringWidth + 4))
            }
            center
        }
        .frame(width: Self.ringSize, height: Self.ringSize)
    }

    /// Heat has no natural full circle, so it sits in the middle as a number.
    @ViewBuilder
    private var center: some View {
        if lanes.contains(where: { $0.category == .thermal }) {
            let status = LaneReadout.status(for: .thermal, coordinator: coordinator)
            Button { navigate(to: .category(.thermal)) } label: {
                VStack(spacing: 0) {
                    Text(value(.thermal) ?? "—")
                        .font(Instrument.Typography.titleNumeric)
                        .foregroundStyle(TraceColor.text(status))
                    Text(LaneReadout.heatWord(coordinator: coordinator) ?? "Heat")
                        .font(Instrument.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 60, height: 60)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Heat")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heat")
            .accessibilityValue(value(.thermal) ?? "No reading")
            .accessibilityAddTraits(.isButton)
        }
    }

    private func ringLabel(_ category: MetricCategory) -> some View {
        let status = LaneReadout.status(for: category, coordinator: coordinator)
        let text = LaneReadout.gauge(for: category, coordinator: coordinator).map { LaneReadout.percent($0 * 100) }
        return Button { navigate(to: .category(category)) } label: {
            VStack(spacing: 1) {
                Text(title(category))
                    .font(Instrument.Typography.captionMedium)
                    .foregroundStyle(CategoryPalette.color(for: category))
                Text(text ?? "—")
                    .font(Instrument.Typography.titleNumeric)
                    .foregroundStyle(TraceColor.text(status))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(unavailableReason(category) ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title(category))
        .accessibilityValue(text ?? "No reading")
        .accessibilityHint("Opens the details")
        .accessibilityAddTraits(.isButton)
    }

    private func row(_ category: MetricCategory) -> some View {
        HomeRow(
            title: title(category),
            value: LaneReadout.rowText(for: category, coordinator: coordinator, preferences: preferences) ?? "—",
            status: LaneReadout.status(for: category, coordinator: coordinator)
        ) { navigate(to: .category(category)) }
            .help(unavailableReason(category) ?? "")
    }

    @ViewBuilder
    private var busiestAppRow: some View {
        if lanes.contains(where: { $0.category == .cpu }) {
            let app = model.apps(for: .cpu).first
            HomeRow(
                title: "Busiest app",
                value: app.map { "\($0.name), \(LaneReadout.appValue($0.value, category: .cpu, preferences: preferences))" } ?? "—",
                status: .fine
            ) { navigate(to: .category(.cpu)) }
        }
    }

    // MARK: - One metric

    private func detail(_ lane: LaneModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: Instrument.Space.xl) {
                gauge(lane)
                    .frame(width: 96, height: 96)
                LaneFacts(category: lane.category, coordinator: coordinator, preferences: preferences, updated: model.snapshot.now)
                    // Facts are live only; they step back while looking at the past.
                    .opacity(model.playhead == nil ? 1 : 0.35)
            }
            .frame(height: 102)

            HistoryHeader(range: $preferences.timelineRange, playheadTime: playheadText)
                .padding(.top, Instrument.Space.m)
                .padding(.bottom, Instrument.Space.xs)
            HistoryGraph(lane: lane, eventBars: model.snapshot.eventBars, playhead: $model.playhead)
                .accessibilityElement()
                .accessibilityLabel("\(title(lane.category)) history")
                .accessibilityValue([playheadTime ?? "Now", shownValue(lane) ?? "No reading"].joined(separator: ", "))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: model.movePlayhead(by: 1)
                    case .decrement: model.movePlayhead(by: -1)
                    @unknown default: break
                    }
                }
            Hairline()
                .padding(.top, Instrument.Space.m)
            AppsSection(model: model, coordinator: coordinator, preferences: preferences, open: lane.category, showsDetails: $showsDetails)
                .padding(.top, Instrument.Space.m)
        }
    }

    @ViewBuilder
    private func gauge(_ lane: LaneModel) -> some View {
        let bar = model.playhead.flatMap { lane.bars[$0] }
        let status = model.playhead == nil ? LaneReadout.status(for: lane.category, coordinator: coordinator) : bar?.status ?? .fine
        if lane.category == .network {
            // Traffic has no maximum, so there is no ring to fill.
            VStack(alignment: .leading, spacing: Instrument.Space.m) {
                rate("Down", model.playhead == nil ? coordinator.latestNetwork?.value.totalBytesInPerSec : bar?.value)
                rate("Up", model.playhead == nil ? coordinator.latestNetwork?.value.totalBytesOutPerSec : bar?.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            // Free space is not recorded over time, so the disk ring always shows now.
            let isPast = model.playhead != nil && lane.category != .disk
            let live = LaneReadout.gauge(for: lane.category, coordinator: coordinator)
            let fraction = isPast ? bar.map { lane.scale.fraction($0.value) } : live
            ZStack {
                Ring(category: lane.category, fraction: fraction, status: status, lineWidth: 11)
                VStack(spacing: 0) {
                    Text(gaugeText(lane, fraction: fraction) ?? "—")
                        .font(Instrument.Typography.titleNumeric)
                        .foregroundStyle(TraceColor.text(status))
                    if lane.category == .disk {
                        Text("used")
                            .font(Instrument.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Instrument.Space.l)
            }
        }
    }

    private func rate(_ label: String, _ bytes: Double?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(Instrument.Typography.captionMedium)
                .foregroundStyle(CategoryPalette.color(for: .network))
            Text(bytes.map { LaneReadout.rate($0, .network, preferences) } ?? "—")
                .font(Instrument.Typography.titleNumeric)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    private func gaugeText(_ lane: LaneModel, fraction: Double?) -> String? {
        switch lane.category {
        case .cpu, .memory, .gpu, .disk: return fraction.map { LaneReadout.percent($0 * 100) }
        default: return shownValue(lane)
        }
    }

    // MARK: - Values

    private func title(_ category: MetricCategory) -> String {
        LaneModel.title(for: category, hasBattery: model.hasBattery)
    }

    private func value(_ category: MetricCategory) -> String? {
        LaneReadout.value(for: category, coordinator: coordinator, preferences: preferences)
    }

    private func shownValue(_ lane: LaneModel) -> String? {
        guard let playhead = model.playhead else { return value(lane.category) }
        return LaneReadout.value(of: lane, bar: playhead, coordinator: coordinator, preferences: preferences)
    }

    private var playheadTime: String? {
        guard let interval = model.interval else { return nil }
        let start = interval.lowerBound.formatted(date: .omitted, time: .shortened)
        guard model.snapshot.range == .day else { return start }
        return "\(start) – \(interval.upperBound.formatted(date: .omitted, time: .shortened))"
    }

    /// The time under the pointer and what was notable then.
    private var playheadText: String? {
        playheadTime.map { "\($0)  \(model.summary(focus: openLane?.category).detail)" }
    }

    private func unavailableReason(_ category: MetricCategory) -> String? {
        if case .unavailable(let reason) = coordinator.categoryAvailability[category] { return reason }
        return nil
    }

    // MARK: - Navigation

    private func navigate(to target: PanelDestination) {
        let target = target.page
        guard target != destination,
              panelController.navigate(from: destination, to: target, drilledIn: target != .overview) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            destination = target
            model.playhead = nil
            showsDetails = false
        }
        hasDrilledIn = target != .overview
        updateEscape()
    }

    /// Esc first returns to now, then to the rings, then closes the popover.
    private func updateEscape() {
        panelController.setCanGoBack(model.playhead != nil || hasDrilledIn, for: destination)
    }

    private func openSettings() {
        PanelChromeActions.openSettings(for: destination, closeTransientIfUnpinned: !isPinned)
    }

    private func handle(_ command: PanelCommand) {
        let pages = [PanelDestination.overview] + lanes.map { .category($0.category) }
        switch command {
        case .back:
            if model.playhead != nil {
                model.playhead = nil
            } else {
                navigate(to: .overview)
            }
            updateEscape()
        case .selectDestination(let index):
            if pages.indices.contains(index) { navigate(to: pages[index]) }
        case .nextDestination:
            navigate(to: destination.stepped(by: 1, in: pages))
        case .previousDestination:
            navigate(to: destination.stepped(by: -1, in: pages))
        case .previousPage:
            if openLane != nil { model.movePlayhead(by: -1) }
        case .nextPage:
            if openLane != nil { model.movePlayhead(by: 1) }
        case .togglePin:
            panelController.togglePin(for: destination)
        case .openPreferences:
            openSettings()
        case .quit:
            PanelChromeActions.quitApp()
        case .showGlossary:
            isShowingGlossary = true
        case .close:
            break
        }
    }
}

/// A name and a value; the whole row opens the metric.
private struct HomeRow: View {
    let title: String
    let value: String
    let status: StatusLevel
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Instrument.Space.m) {
                Text(title)
                    .font(Instrument.Typography.headline)
                    .foregroundStyle(isHovered ? Color.primary : Color.secondary)
                Spacer(minLength: Instrument.Space.s)
                Text(value)
                    .font(Instrument.Typography.laneValue)
                    .foregroundStyle(TraceColor.text(status))
                    .truncationMode(.middle)
            }
            .lineLimit(1)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(.isButton)
    }
}
