import AppKit
import SwiftUI
import iStatsCore

/// The Settings window: search, pages and the opened Mac on the left, one page on the right.
struct CutawaySettings: View {
    @ObservedObject var store: PreferencesStore
    /// Not observed: it announces every reading. `feed` tells what matters here.
    let coordinator: MetricsCoordinator
    @ObservedObject var navigation: SettingsNavigationModel
    let actions: SettingsActions
    let updates: UpdateManager
    let cache: PictureCache
    @StateObject private var feed: SettingsFeed

    init(
        store: PreferencesStore, coordinator: MetricsCoordinator, navigation: SettingsNavigationModel, actions: SettingsActions = .live,
        updates: UpdateManager = .shared, cache: PictureCache = .shared
    ) {
        self.store = store
        self.coordinator = coordinator
        self.navigation = navigation
        self.actions = actions
        self.updates = updates
        self.cache = cache
        _feed = StateObject(wrappedValue: SettingsFeed(coordinator: coordinator, store: store))
    }

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebarColumn(state: feed.state, navigation: navigation, cache: cache)
                .frame(width: Cutaway.SettingsSize.sidebar)
                .background(Cutaway.color(light: CutawayPalette.sidebar(dark: false), dark: CutawayPalette.sidebar(dark: true)))
                .overlay(alignment: .trailing) {
                    Cutaway.color(light: CutawayPalette.sidebarEdge(dark: false), dark: CutawayPalette.sidebarEdge(dark: true)).frame(width: 1)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Settings pages")
                .accessibilitySortPriority(1)
            page
                .id(navigation.selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .contain)
        }
        .background(SettingsLight(cache: cache))
        .background(WindowSight { feed.setSeen($0) })
        .ignoresSafeArea()
        .frame(minWidth: Cutaway.SettingsSize.smallestWindow.width, minHeight: Cutaway.SettingsSize.smallestWindow.height)
    }

    // MARK: - Pages

    @ViewBuilder
    private var page: some View {
        let hasBattery = feed.state.hasBattery
        switch navigation.selection {
        case .general: BasicsPage(store: store, state: feed.state, navigation: navigation, actions: actions)
        case .about: AboutPage(store: store, coordinator: coordinator, navigation: navigation, actions: actions, updates: updates)
        // The pages of the older window, until 10.19 and 10.20 replace them.
        case .menuBar: OlderPage(title: "Your menu bar") { MenuBarSettingsView(store: store, coordinator: coordinator) }
        case .category(let category):
            OlderPage(title: category.displayName(hasBattery: hasBattery)) {
                CategorySettingsView(category: category, store: store, coordinator: coordinator, hasBattery: hasBattery)
            }
        case .notifications: OlderPage(title: "When to speak up") { NotificationsSettingsPage(store: store, coordinator: coordinator) }
        }
    }
}

/// A page of the older window below the new heading, on the new light.
private struct OlderPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle(title).foregroundStyle(settingsColors.text)
                .padding(EdgeInsets(top: 28, leading: 32, bottom: 0, trailing: 32))
            content.scrollContentBackground(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The light behind the whole window. It is drawn once and stretched with the window: a resize would otherwise draw and
/// keep a picture for every size on the way.
private struct SettingsLight: View {
    let cache: PictureCache
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @StateObject private var layers = KeptLayers()

    private struct Art: PictureArt {
        let id = "settings-light"
        /// Without the sidebar, which keeps its width.
        func drawBack(_ painter: Painter) { painter.settingsLight(window: painter.size, sidebarWidth: 0) }
    }

    var body: some View {
        let key = PictureCache.Key(art: Art().id, size: Cutaway.SettingsSize.window, isDark: colorScheme == .dark, scale: displayScale)
        ZStack {
            settingsColors.base
            if let image = layers.pictures?.back { KeptImage(image: image, scale: displayScale) }
        }
        .onAppear { layers.show(Art(), key, in: cache) }
        .onChange(of: key) { layers.show(Art(), $0, in: cache) }
        .onDisappear { layers.hide() }
        .accessibilityHidden(true)
    }
}

// MARK: - Sidebar

private struct SettingsSidebarColumn: View {
    let state: SettingsFeed.State
    @ObservedObject var navigation: SettingsNavigationModel
    let cache: PictureCache

    @State private var query = ""
    /// The result that Return opens.
    @State private var chosen = 0
    @FocusState private var isSearching: Bool

    private var found: [SettingsSearchIndex.Entry] {
        SettingsSearchIndex.search(query, hasBattery: state.hasBattery, hasFans: state.hasFans)
    }
    private var isLooking: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            search
                .padding(EdgeInsets(
                    top: Cutaway.SettingsSize.windowButtons, leading: Cutaway.SettingsSize.sidebarInset, bottom: 10,
                    trailing: Cutaway.SettingsSize.sidebarInset))
                .zIndex(1)
            if isLooking { results } else { pages }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            Button("Search settings") { isSearching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
        }
    }

    // MARK: Pages

    private var pages: some View {
        VStack(spacing: 0) {
            // Everything fits from 640 pt. A lower window scrolls.
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach([SettingsSection.general, .menuBar, .notifications]) { row($0) }
                    SettingsMap(state: state, navigation: navigation, cache: cache)
                }
            }
            row(.about).padding(.bottom, Cutaway.SettingsSize.sidebarInset)
        }
    }

    private func row(_ section: SettingsSection) -> some View {
        SidebarRow(section: section, isSelected: navigation.selection == section) { navigation.select(section) }
            .padding(.horizontal, Cutaway.SettingsSize.sidebarInset)
    }

    // MARK: Search

    private var search: some View {
        HStack(spacing: 8) {
            PartIcon.search.view(.search)
            TextField("", text: $query)
                .background(alignment: .leading) {
                    if query.isEmpty {
                        Text("Search settings").cutaway(Cutaway.Typography.settingsSearch).foregroundStyle(settingsColors.secondTextOnCard).fixedSize()
                            .accessibilityHidden(true)
                    }
                }
                .textFieldStyle(.plain).font(Cutaway.Typography.settingsSearch.font).focused($isSearching)
                .onExitCommand { if query.isEmpty { isSearching = false } else { query = "" } }
                .onMoveCommand(perform: move)
                .onSubmit { if found.indices.contains(chosen) { navigation.open(found[chosen]) } }
                .onChange(of: query) { _ in chosen = 0 }
                .accessibilityLabel("Search settings")
            if !query.isEmpty {
                Button { query = "" } label: { PartIcon.cross.view(.search).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear the search")
                    .padding(.trailing, -6)
            }
        }
        .foregroundStyle(settingsColors.text)
        .padding(.horizontal, 14)
        .frame(height: Cutaway.SettingsSize.search)
        .background(CardGround(destination: .overview, radius: Cutaway.SettingsSize.search / 2))
        .contentShape(Capsule())
        .onTapGesture { isSearching = true }
    }

    /// The arrow keys walk through the results, or through the pages while nothing is searched for.
    private func move(_ direction: MoveCommandDirection) {
        guard direction == .up || direction == .down else { return }
        let step = direction == .down ? 1 : -1
        if isLooking {
            chosen = min(max(0, found.count - 1), max(0, chosen + step))
            return
        }
        let pages = SettingsSection.allSections(hasBattery: state.hasBattery).filter { state.hasFans || $0 != .category(.fan) }
        guard let index = pages.firstIndex(of: navigation.selection), pages.indices.contains(index + step) else { return }
        navigation.select(pages[index + step])
    }

    @ViewBuilder
    private var results: some View {
        let found = found
        if found.isEmpty {
            Text("No setting is called “\(query)”.").cutaway(Cutaway.Typography.body).foregroundStyle(settingsColors.secondTextOnLight)
                .fixedSize(horizontal: false, vertical: true)
                .padding(EdgeInsets(top: 8, leading: 30, bottom: 0, trailing: 22))
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(found.enumerated()), id: \.element.id) { index, entry in
                            ResultRow(entry: entry, hasBattery: state.hasBattery, isChosen: index == chosen) {
                                chosen = index
                                navigation.open(entry)
                            }
                            .id(index)
                        }
                    }
                    .padding(EdgeInsets(
                        top: 0, leading: Cutaway.SettingsSize.sidebarInset, bottom: Cutaway.SettingsSize.sidebarInset,
                        trailing: Cutaway.SettingsSize.sidebarInset))
                }
                .onChange(of: chosen) { proxy.scrollTo($0) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(found.count == 1 ? "1 result" : "\(found.count) results")
        }
    }
}

private struct SidebarRow: View {
    let section: SettingsSection
    let isSelected: Bool
    let select: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: select) {
            HStack(spacing: 11) {
                SectionIcon(section: section)
                Text(section.pageTitle()).cutaway(Cutaway.Typography.sidebarItem)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? settingsColors.buttonText : settingsColors.text)
            .padding(.leading, 6)
            .padding(.trailing, 14)
            .frame(height: Cutaway.SettingsSize.sidebarItem)
            .background(Capsule(style: .circular).fill(isSelected ? settingsColors.button : isHovered ? settingsColors.track : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(section.pageTitle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("settings.sidebar.\(section.storageKey)")
    }
}

/// The icon of a page in its circle.
private struct SectionIcon: View {
    let section: SettingsSection
    var hasBattery = true

    var body: some View {
        let icon = icon.view(.sidebar).frame(width: 30, height: 30)
        if case .category(let category) = section {
            icon.foregroundStyle(Color(PaletteContrast.white)).background(Circle().fill(SettingsTint(category: category).fill))
        } else {
            icon.foregroundStyle(Color(CutawayPalette.sidebarIconInk)).background(Circle().fill(ground))
        }
    }

    private var ground: Color {
        section == .notifications ? Color(CutawayPalette.sidebarAlertIcon)
            : Cutaway.color(light: CutawayPalette.sidebarIcon(dark: false), dark: CutawayPalette.sidebarIcon(dark: true))
    }

    private var icon: PartIcon {
        switch section {
        case .general: return .gear
        case .menuBar: return .menubar
        case .notifications: return .bell
        case .about: return .info
        case .category(let category): return SettingsMapContent.icon(category, hasBattery)
        }
    }
}

private struct ResultRow: View {
    let entry: SettingsSearchIndex.Entry
    let hasBattery: Bool
    let isChosen: Bool
    let open: () -> Void
    @State private var isHovered = false

    private var isPage: Bool { entry.option == .page(entry.section) }

    var body: some View {
        let page = entry.section.pageTitle(hasBattery: hasBattery)
        Button(action: open) {
            HStack(spacing: 11) {
                SectionIcon(section: entry.section, hasBattery: hasBattery)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(settingsColors.text)
                    Text(isPage ? "Page" : "in \(page)").cutaway(Cutaway.Typography.small).foregroundStyle(settingsColors.secondTextOnLight)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 12))
            .background(RoundedRectangle(cornerRadius: 21, style: .circular).fill(isChosen || isHovered ? settingsColors.track : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(isPage ? "\(entry.title), page" : "\(entry.title), in \(page)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
