import SwiftUI
import AppKit
import iStatsCore

/// The popover: Overview is home, each category is one page, and the panel navigates in place.
public struct PopoverRootView: View {
    @ObservedObject public var coordinator: MetricsCoordinator
    @ObservedObject public var preferences: PreferencesStore
    @ObservedObject private var panelController = PanelController.shared

    @State private var destination: PanelDestination
    @State private var bodyHeight: CGFloat?
    @State private var isShowingGlossary = false
    @State private var expandedPages: Set<String> = []

    public init(
        destination: PanelDestination = .overview,
        coordinator: MetricsCoordinator = .shared,
        preferences: PreferencesStore = .shared,
        expanded: Bool = false
    ) {
        self.coordinator = coordinator
        self.preferences = preferences
        _destination = State(initialValue: destination.page)
        _expandedPages = State(initialValue: expanded ? [destination.page.storageKey] : [])
    }

    private var hasBattery: Bool {
        coordinator.latestPower?.value.hasBattery ?? true
    }

    private var pages: [PanelDestination] {
        PanelDestination.pages(enabled: preferences.enabledCategories, hasBattery: hasBattery)
    }

    private var isPinned: Bool {
        panelController.isPinned(for: destination)
    }

    private static let headerHeight: CGFloat = 52
    private static var maxBodyHeight: CGFloat {
        Instrument.Size.maxHeight - headerHeight - Instrument.Space.l
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(height: Self.headerHeight)
                .padding(.horizontal, PageStyle.horizontalPadding)

            ScrollView(.vertical, showsIndicators: false) {
                page
                    .padding(.horizontal, PageStyle.horizontalPadding)
                    .padding(.bottom, Instrument.Space.xs)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: PageBodyHeightKey.self, value: proxy.size.height)
                        }
                    )
            }
            .frame(height: bodyHeight.map { min($0, Self.maxBodyHeight) })
            .fixedSize(horizontal: false, vertical: bodyHeight == nil)
            .onPreferenceChange(PageBodyHeightKey.self) { height in
                if height > 0, abs((bodyHeight ?? 0) - height) > 0.5 {
                    bodyHeight = height
                }
            }
        }
        .padding(.bottom, Instrument.Space.l)
        .frame(width: Instrument.Size.panelWidth)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: PanelContentHeightKey.self,
                    value: bodyHeight == nil ? 0 : proxy.size.height
                )
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: .panelCommandReceived)) { notification in
            if let target = notification.userInfo?["destination"] as? PanelDestination, target.page != destination {
                return
            }
            if let command = notification.object as? PanelCommand {
                handle(command)
            }
        }
        .sheet(isPresented: $isShowingGlossary) {
            GlossarySheetView(
                destination: destination,
                enabledCategories: preferences.enabledCategories,
                hasBattery: hasBattery,
                onDismiss: { isShowingGlossary = false }
            )
        }
        .onAppear { coordinator.startProcessDemand() }
        .onDisappear { coordinator.stopProcessDemand() }
    }

    // MARK: - Header

    private var tiles: [OverviewTileModel] {
        OverviewPage.tiles(coordinator: coordinator, preferences: preferences)
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: Instrument.Space.xs) {
            if let category = destination.category {
                HeaderButton(systemImage: "chevron.left", label: "Back to Overview") {
                    navigate(to: .overview)
                }
                .padding(.leading, -Instrument.Space.s)
                Text(category.pageTitle(hasBattery: hasBattery))
                    .font(Instrument.Typography.title)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Instrument.Space.m)
            } else {
                verdictTitle
                Spacer(minLength: Instrument.Space.m)
                HeaderButton(
                    systemImage: coordinator.isSamplingPaused ? "play.fill" : "pause.fill",
                    label: coordinator.isSamplingPaused ? "Resume sampling" : "Pause sampling"
                ) {
                    coordinator.toggleSamplingPaused()
                }
            }
            HeaderButton(systemImage: isPinned ? "pin.fill" : "pin", label: isPinned ? "Unpin" : "Pin", isOn: isPinned) {
                panelController.togglePin(for: destination)
            }
            menu
        }
    }

    private var verdictTitle: some View {
        let verdict = OverviewPage.verdict(tiles: tiles, coordinator: coordinator, preferences: preferences)
        let subtitle = [
            verdict.detail,
            verdict.detail == nil ? "Up \(Units.formatUptime(ProcessInfo.processInfo.systemUptime))" : nil,
            verdict.detail == nil ? coordinator.latestGPU?.value.deviceName : nil
        ].compactMap { $0 }.joined(separator: " · ")

        return Button {
            if let category = verdict.category {
                navigate(to: .category(category))
            }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(verdict.title)
                    .font(Instrument.Typography.title)
                    .foregroundStyle(PageStyle.valueColor(for: verdict.status))
                Text(subtitle)
                    .font(Instrument.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(verdict.category != nil)
    }

    private var menu: some View {
        Menu {
            let action = PanelQuickAction.menu(for: destination, hasBattery: hasBattery)
            Button(action.title) {
                PanelChromeActions.perform(action, destination: destination)
            }
            if destination != .overview {
                Button(coordinator.isSamplingPaused ? "Resume Sampling" : "Pause Sampling") {
                    coordinator.toggleSamplingPaused()
                }
            }
            Button("What Do These Mean?") { isShowingGlossary = true }
            Divider()
            Button("Settings…") { openSettings() }
                .keyboardShortcut(",", modifiers: .command)
            Button("Quit iStats") { PanelChromeActions.quitApp() }
                .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(Instrument.Typography.icon(Instrument.Icon.medium, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 24, height: 24)
        .foregroundStyle(.secondary)
        .accessibilityLabel("More")
    }

    // MARK: - Page

    @ViewBuilder
    private var page: some View {
        let expanded = Binding<Bool>(
            get: { expandedPages.contains(destination.storageKey) },
            set: { isOn in
                if isOn {
                    expandedPages.insert(destination.storageKey)
                } else {
                    expandedPages.remove(destination.storageKey)
                }
            }
        )
        switch destination.category {
        case nil:
            OverviewPage(coordinator: coordinator, preferences: preferences) { category in
                navigate(to: .category(category), drilling: true)
            }
        case .cpu?:
            CPUPage(coordinator: coordinator, preferences: preferences, expanded: expanded)
        case .memory?:
            MemoryPage(coordinator: coordinator, preferences: preferences, expanded: expanded)
        case .gpu?:
            GPUPage(coordinator: coordinator, preferences: preferences, expanded: expanded)
        case .thermal?, .fan?:
            ThermalsPage(coordinator: coordinator, preferences: preferences, expanded: expanded)
        case .network?:
            NetworkPage(coordinator: coordinator, preferences: preferences, expanded: expanded)
        case .disk?:
            DiskPage(coordinator: coordinator, preferences: preferences, expanded: expanded)
        case .power?:
            PowerPage(coordinator: coordinator, preferences: preferences, expanded: expanded)
        }
    }

    // MARK: - Navigation

    private func navigate(to target: PanelDestination, drilling: Bool = false) {
        let target = target.page
        guard target != destination else { return }
        // A pinned panel for the target already exists: the controller fronts it instead.
        guard panelController.navigate(from: destination, to: target, drilledIn: drilling) else { return }
        destination = target
    }

    private func openSettings() {
        PanelChromeActions.openSettings(for: destination, closeTransientIfUnpinned: !isPinned)
    }

    private func handle(_ command: PanelCommand) {
        switch command {
        case .back:
            navigate(to: .overview)
        case .selectDestination(let index):
            if pages.indices.contains(index) {
                navigate(to: pages[index])
            }
        case .nextDestination, .nextPage:
            navigate(to: destination.stepped(by: 1, in: pages))
        case .previousDestination, .previousPage:
            navigate(to: destination.stepped(by: -1, in: pages))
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

private struct PageBodyHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
