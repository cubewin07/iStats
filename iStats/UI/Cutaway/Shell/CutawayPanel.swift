import SwiftUI
import iStatsCore

/// The frame every Cutaway panel shares: light, picture, strip, tabs, cards and bottom bar.
///
/// The window has one height, that of the panel or of a low screen. `StageLayout` divides it, so a change of tab moves
/// the parts inside and never the window.
struct CutawayPanel<Picture: View, Cards: View>: View {
    let destination: PanelDestination
    @ViewBuilder let picture: (PictureStage) -> Picture
    /// The cards of a tab. Asked only when there are readings, also old ones while paused.
    @ViewBuilder let cards: (PopoverTab, PictureStage.Moment) -> Cards

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let rememberLastTab: Bool
    @StateObject private var feed: PanelFeed
    @ObservedObject private var controller = PanelController.shared
    @State private var selection: PopoverTab
    @State private var explained: MetricTerm?
    @State private var isShowingHelp = false
    @StateObject private var card: AppCardModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        destination: PanelDestination, initialTab: PopoverTab = .overview, rememberLastTab: Bool = true,
        coordinator: MetricsCoordinator, preferences: PreferencesStore,
        @ViewBuilder picture: @escaping (PictureStage) -> Picture,
        @ViewBuilder cards: @escaping (PopoverTab, PictureStage.Moment) -> Cards
    ) {
        self.destination = destination
        self.coordinator = coordinator
        self.preferences = preferences
        self.rememberLastTab = rememberLastTab
        self.picture = picture
        self.cards = cards
        _feed = StateObject(wrappedValue: PanelFeed(destination: destination, coordinator: coordinator, preferences: preferences))
        _selection = State(initialValue: initialTab)
        _card = StateObject(wrappedValue: AppCardModel(coordinator: coordinator))
    }

    private var state: PanelFrameState { feed.state }
    private var tabs: [PopoverTab] {
        CutawayTabs.tabs(for: destination, hasBattery: state.hasBattery, hasFans: state.hasFans)
    }
    /// A saved tab may belong to the old interface or to another Mac.
    private var tab: PopoverTab {
        CutawayTabs.opening(selection, for: destination, hasBattery: state.hasBattery, hasFans: state.hasFans)
    }
    private var isPinned: Bool { controller.isPinned(for: destination) }

    var body: some View {
        GeometryReader { proxy in
            frame(height: proxy.size.height)
        }
        .frame(width: Cutaway.Size.panelWidth)
        .frame(minHeight: 0, idealHeight: Cutaway.Size.panelHeight, maxHeight: Cutaway.Size.panelHeight)
        .background(WindowSight { feed.setSeen($0) })
        .background(PanelLink(
            closeOverlay: isShowingHelp || explained != nil || card.openedKey != nil ? { closeOverlay() } : nil,
            reading: { [weak feed] in feed?.readingToCopy() }, command: handle,
            overviewPart: { [weak coordinator] category, height in
                coordinator.flatMap { OverviewPanelPicture.part(category, panelHeight: height, coordinator: $0) }
            }))
        .environment(\.explain) { term in explained = explained == term ? nil : term }
        .environment(\.openApp) { app in
            explained = nil
            withAnimation(slide) { card.open(app) }
        }
        .environment(\.openedApp, card.openedKey)
        .environment(\.openTab) { select($0) }
    }

    // MARK: - Parts

    private func frame(height: CGFloat) -> some View {
        let layout = StageLayout(
            for: destination, tab: tab, availableHeight: height, hasStrip: state.strip != nil, hasBattery: state.hasBattery,
            hasFans: state.hasFans)
        let stage = PictureStage(
            for: destination, tab: tab, availableHeight: height, hasStrip: state.strip != nil, hasBattery: state.hasBattery,
            hasFans: state.hasFans, moment: state.moment)
        let picturePart = layout?.picture ?? stage.height
        return ZStack(alignment: .top) {
            LayeredPicture(
                art: PanelLightArt(destination: destination), size: PanelLightArt.size, ground: Cutaway.colors(for: destination).base
            ) { EmptyView() }
                .frame(height: height, alignment: .top)
                .accessibilityHidden(true)
            MovingEdge(edge: picturePart) { edge in
                let isMoving = abs(edge - picturePart) > 0.5
                picture(stage.keepingDrawing(isMoving && edge > picturePart))
                    // While the edge moves, nothing of the drawing may be read through the cards.
                    .frame(height: edge + (stage.showsDrawing && !isMoving ? PictureStage.bleed : 0), alignment: .top)
                    .clipped()
                    .accessibilityElement(children: .contain)
                    .accessibilitySortPriority(2)
                page.padding(.top, edge)
            }
            PanelHeader(
                destination: destination, name: state.name, isPaused: state.isPaused, isPinned: isPinned, hasBattery: state.hasBattery,
                actions: actions)
                .accessibilitySortPriority(3)
        }
        .frame(width: Cutaway.Size.panelWidth, height: height, alignment: .top)
        .clipped()
        .accessibilityHidden(isShowingHelp || card.openedKey != nil)
        .overlay(alignment: .bottom) { appCard(height: height) }
        .overlay(alignment: .bottom) {
            if let explained { ExplanationCard(entry: MetricGlossary.entry(for: explained)) { self.explained = nil } }
        }
        .overlay {
            if isShowingHelp {
                PanelHelp(destination: destination, enabled: state.enabled, hasBattery: state.hasBattery) { isShowingHelp = false }
            }
        }
    }

    /// Everything below the picture.
    private var page: some View {
        VStack(spacing: 0) {
            if let strip = state.strip {
                StripView(
                    destination: destination, strip: strip, resume: actions.togglePause, act: act,
                    hide: { $0.forEach(coordinator.dismissAlert) })
            }
            if let category = destination.category, !tabs.isEmpty {
                TabBar(category: category, tabs: tabs, selected: tab, select: select)
            }
            cardArea
            BottomBar(destination: destination, hasBattery: state.hasBattery, feed: feed.bar, select: actions.go)
        }
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(1)
    }

    /// The panel stays visible behind the card, but dimmed. A click on it closes the card.
    private func appCard(height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            if card.openedKey != nil {
                Button { withAnimation(slide) { card.close() } } label: { Color(CutawayPalette.scrim).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                AppCard(
                    destination: destination, maxHeight: height - Cutaway.Size.header, model: card, content: card.content,
                    coordinator: coordinator, preferences: preferences,
                    showInFinder: showInFinder,
                    openActivityMonitor: { actions.perform(.ribbon(for: .cpu)) })
                    .environment(\.isChartPaused, state.moment == .paused)
                    // Another app is another card.
                    .id(card.openedKey)
                    .transition(.modifier(active: SlidDown(share: 1), identity: SlidDown(share: 0)))
            }
        }
        .frame(width: Cutaway.Size.panelWidth, height: height, alignment: .bottom)
        .clipped()
        .accessibilityHidden(isShowingHelp)
    }

    private var slide: Animation? { reduceMotion || state.isLowPower ? nil : .easeOut(duration: 0.22) }

    private var cardArea: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: Cutaway.Space.cardGap) {
                if let empty = state.empty {
                    EmptyStateCard(
                        destination: destination, state: empty, isUnavailable: state.moment != .paused, openSettings: actions.openSettings,
                        tryAgain: { destination.category.map(coordinator.triggerImmediateSample) }, copyDiagnostics: coordinator.copyDiagnostics)
                } else if state.moment == .first, destination == .overview {
                    OverviewWaiting()
                } else if state.moment == .first {
                    WaitingCard(destination: destination, tab: tab)
                } else {
                    cards(tab, state.moment)
                }
            }
            .padding(EdgeInsets(top: 10, leading: Cutaway.Space.cardInset, bottom: 8, trailing: Cutaway.Space.cardInset))
        }
        .id(tab)
        .frame(maxHeight: .infinity)
    }

    // MARK: - Actions

    private var actions: PanelActions {
        let staysOpen = isPinned
        return PanelActions(
            go: { if $0 != destination { controller.swap(to: $0, from: destination) } },
            togglePause: { coordinator.toggleSamplingPaused() },
            openSettings: { PanelChromeActions.openSettings(for: destination, closeTransientIfUnpinned: !staysOpen) },
            togglePin: { controller.togglePin(for: destination) },
            close: { staysOpen ? controller.unpin(destination: destination) : controller.close() },
            showHelp: {
                explained = nil
                isShowingHelp = true
            },
            openUpdate: { PanelChromeActions.openUpdate(from: destination, closeTransientIfUnpinned: !staysOpen) },
            perform: { PanelChromeActions.perform($0, closeTransientIfUnpinned: !staysOpen, destination: destination) },
            quit: { PanelChromeActions.quitApp() })
    }

    private func act(_ action: PanelStrip.Alert.Action) {
        switch action {
        case .open(let quick): actions.perform(quick)
        }
    }

    /// Like the other buttons that open something else: a panel that is not pinned makes room.
    private func showInFinder(_ path: String) {
        if !isPinned { controller.close() }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private func closeOverlay() {
        if isShowingHelp {
            isShowingHelp = false
        } else if explained != nil {
            explained = nil
        } else {
            withAnimation(slide) { card.escape() }
        }
    }

    private func select(_ next: PopoverTab) {
        guard next != tab else { return }
        withAnimation(slide) { selection = next }
        explained = nil
        if rememberLastTab, let category = destination.category { preferences.setLastSelectedTab(next, for: category) }
    }

    private func handle(_ command: PanelCommand) {
        switch command {
        case .previousPage, .nextPage:
            guard !isShowingHelp, card.openedKey == nil, let index = tabs.firstIndex(of: tab) else { return }
            let next = index + (command == .nextPage ? 1 : -1)
            if tabs.indices.contains(next) { select(tabs[next]) }
        case .selectDestination(let index):
            if state.destinations.indices.contains(index) { actions.go(state.destinations[index]) }
        case .nextDestination: actions.go(neighbor(1))
        case .previousDestination: actions.go(neighbor(-1))
        case .togglePin: actions.togglePin()
        case .openPreferences: actions.openSettings()
        case .quit: actions.quit()
        case .showGlossary: if isShowingHelp { isShowingHelp = false } else { actions.showHelp() }
        case .close: actions.close()
        }
    }

    private func neighbor(_ offset: Int) -> PanelDestination {
        destination.neighbor(offset: offset, in: state.destinations.compactMap(\.category))
    }
}

/// The edge between the picture and the page while a tab changes.
///
/// It gives the place of every step to the layout, and the parts themselves do not animate. Left to SwiftUI, the glass of
/// the cards (an AppKit layer) is in its new place at once while the words follow, and the cards of both tabs fade into
/// each other, so that two texts stand on one spot.
private struct MovingEdge<Content: View>: View, Animatable {
    var edge: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    nonisolated var animatableData: CGFloat {
        get { edge }
        set { edge = newValue }
    }

    var body: some View {
        ZStack(alignment: .top) { content(edge) }.transaction { $0.animation = nil }
    }
}

/// A card at the lower edge, out of sight by a share of its height. For the same reason as `MovingEdge`, the layout moves
/// it: with `.move` the icon and the longer part of the card stood in their places before the card had arrived.
private struct SlidDown: ViewModifier, Animatable {
    var share: CGFloat

    nonisolated var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func body(content: Content) -> some View {
        content.transaction { $0.animation = nil }.alignmentGuide(.bottom) { $0[.bottom] - share * $0.height }
    }
}

private struct OpenTabKey: EnvironmentKey {
    static let defaultValue: @MainActor (PopoverTab) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Shows another tab of the same panel. The frame supplies it, as it does `openApp`.
    var openTab: @MainActor (PopoverTab) -> Void {
        get { self[OpenTabKey.self] }
        set { self[OpenTabKey.self] = newValue }
    }
}

/// Connects the window's keyboard to the panel in it.
private struct PanelLink: NSViewRepresentable {
    let closeOverlay: (() -> Void)?
    let reading: () -> String?
    let command: (PanelCommand) -> Void
    let overviewPart: (MetricCategory, CGFloat) -> PanelMove.Part?

    func makeNSView(context: Context) -> LinkView { LinkView() }
    func updateNSView(_ view: LinkView, context: Context) {
        view.link = self
        view.connect()
    }

    final class LinkView: NSView {
        var link: PanelLink?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); connect() }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let panel = window as? MetricPanel, newWindow !== panel, panel.contentOwner === self {
                panel.closeOverlay = nil
                panel.readingToCopy = nil
                panel.contentCommand = nil
                panel.overviewPart = nil
            }
            super.viewWillMove(toWindow: newWindow)
        }

        func connect() {
            guard let panel = window as? MetricPanel, let link else { return }
            panel.contentOwner = self
            panel.closeOverlay = link.closeOverlay
            panel.readingToCopy = link.reading
            panel.contentCommand = link.command
            panel.overviewPart = link.overviewPart
        }
    }
}
