import SwiftUI
import AppKit
import iStatsCore

/// The popover (ADR 0014): one surface where every metric shares one timeline.
public struct RewindView: View {
    /// Not observed: `model` watches it and redraws once per batch of readings.
    private let coordinator: MetricsCoordinator
    @ObservedObject private var preferences: PreferencesStore
    @ObservedObject private var panelController = PanelController.shared
    @StateObject private var model: TimelineModel

    @State private var destination: PanelDestination
    @State private var showsDetails: Bool
    /// True after opening a lane by hand, so Esc closes it before the popover.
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

    /// `playhead` and `showsDetails` let tests render a rewound or detailed state.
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

    private var lanes: [LaneModel] { model.snapshot.lanes }
    private var open: MetricCategory? {
        destination.category.flatMap { category in lanes.contains { $0.category == category } ? category : nil }
    }
    private var isPinned: Bool { panelController.isPinned(for: destination) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(height: 44)
                .padding(.bottom, Instrument.Space.m)

            if lanes.isEmpty {
                Text("All metrics are turned off. Turn one on in Settings.")
                    .font(Instrument.Typography.headline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, Instrument.Space.xxl)
            } else {
                timeline
                Hairline()
                    .padding(.top, Instrument.Space.m)
                AppsSection(
                    model: model,
                    coordinator: coordinator,
                    preferences: preferences,
                    open: open,
                    showsDetails: $showsDetails
                )
                .padding(.top, Instrument.Space.m)
            }
        }
        .padding(.horizontal, Instrument.Space.xl)
        .padding(.top, Instrument.Space.l)
        .padding(.bottom, Instrument.Space.l)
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
        let summary = model.summary(focus: open)
        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.title)
                    .font(Instrument.Typography.verdict)
                    .foregroundStyle(model.playhead == nil ? TraceColor.text(summary.status) : Color.primary)
                    .accessibilityAddTraits(.isHeader)
                Text(summary.detail)
                    .font(Instrument.Typography.body)
                    .foregroundStyle(model.playhead != nil && summary.status >= .warning ? TraceColor.text(summary.status) : Color.secondary)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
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

    // MARK: - Timeline

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lanes) { lane in
                    laneView(lane)
                }
            }
            .frame(height: LaneMetrics.stackHeight(lanes: lanes.count), alignment: .top)
            TimeAxis(
                range: $preferences.timelineRange,
                eventBars: model.snapshot.eventBars,
                playhead: model.playhead,
                playheadTime: playheadTime
            )
        }
        .overlay(alignment: .topLeading) { playheadLine }
        .contentShape(Rectangle())
        // One hover area for all lanes, so crossing from one to the next never jumps back to now.
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): setPlayhead(LaneMetrics.bar(atX: point.x))
            case .ended: setPlayhead(nil)
            }
        }
        .onChange(of: preferences.timelineRange) { _ in model.playhead = nil }
    }

    private func laneView(_ lane: LaneModel) -> some View {
        let isOpen = lane.category == open
        let height = open == nil
            ? LaneMetrics.stackHeight(lanes: lanes.count) / CGFloat(lanes.count)
            : isOpen ? LaneMetrics.openPlotHeight : LaneMetrics.compactHeight
        let title = LaneModel.title(for: lane.category, hasBattery: model.hasBattery)
        let value = model.playhead.map {
            LaneReadout.value(of: lane, bar: $0, coordinator: coordinator, preferences: preferences)
        } ?? LaneReadout.value(for: lane.category, coordinator: coordinator, preferences: preferences)
        let status = model.playhead.map { lane.bars[$0]?.status ?? .fine }
            ?? LaneReadout.status(for: lane.category, coordinator: coordinator)

        return VStack(alignment: .leading, spacing: 0) {
            Button { toggle(lane.category) } label: {
                LaneRow(
                    lane: lane, title: title, value: value, status: status, playhead: model.playhead,
                    height: height, isOpen: isOpen, isQuiet: open != nil && !isOpen
                )
            }
            .buttonStyle(.plain)
            .help(unavailableReason(lane.category) ?? "")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue([playheadTime, value ?? "No reading", status >= .warning ? "Problem" : nil].compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint(isOpen ? "Closes the details" : "Opens the details")
            .accessibilityAddTraits(.isButton)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: model.movePlayhead(by: 1)
                case .decrement: model.movePlayhead(by: -1)
                @unknown default: break
                }
            }

            if isOpen {
                LaneFacts(category: lane.category, coordinator: coordinator, preferences: preferences, updated: model.snapshot.now)
                    .frame(height: LaneMetrics.factsHeight, alignment: .top)
                    .padding(.leading, LaneMetrics.plotX)
                    // Facts are live only; they step back while looking at the past.
                    .opacity(model.playhead == nil ? 1 : 0.35)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var playheadLine: some View {
        if let playhead = model.playhead {
            let height = LaneMetrics.stackHeight(lanes: lanes.count) + 6
            // Facts are not part of the timeline, so the line skips them.
            let openIndex = open.flatMap { category in lanes.firstIndex { $0.category == category } }
            let factsTop = openIndex.map { CGFloat($0) * LaneMetrics.compactHeight + LaneMetrics.openPlotHeight }
            Path { path in
                path.addRect(CGRect(x: 0, y: 0, width: 1, height: factsTop ?? height))
                if let factsTop {
                    let resume = factsTop + LaneMetrics.factsHeight
                    path.addRect(CGRect(x: 0, y: resume, width: 1, height: max(0, height - resume)))
                }
            }
            .fill(Color.primary)
            .frame(width: 1, height: height)
            .offset(x: LaneMetrics.plotX + CGFloat(playhead) * LaneMetrics.pitch + 0.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var playheadTime: String? {
        guard let interval = model.interval else { return nil }
        let start = interval.lowerBound.formatted(date: .omitted, time: .shortened)
        guard model.snapshot.range == .day else { return start }
        return "\(start) – \(interval.upperBound.formatted(date: .omitted, time: .shortened))"
    }

    private func unavailableReason(_ category: MetricCategory) -> String? {
        if case .unavailable(let reason) = coordinator.categoryAvailability[category] { return reason }
        return nil
    }

    private func setPlayhead(_ bar: Int?) {
        if model.playhead != bar { model.playhead = bar }
    }

    // MARK: - Navigation

    private func toggle(_ category: MetricCategory) {
        navigate(to: category == open ? .overview : .category(category))
    }

    private func navigate(to target: PanelDestination) {
        let target = target.page
        guard target != destination,
              panelController.navigate(from: destination, to: target, drilledIn: target != .overview) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            destination = target
            showsDetails = false
        }
        hasDrilledIn = target != .overview
        updateEscape()
    }

    /// Esc first returns to now, then closes a lane opened by hand, then closes the popover.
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
            model.movePlayhead(by: -1)
        case .nextPage:
            model.movePlayhead(by: 1)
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
