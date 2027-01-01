import SwiftUI
import iStatsCore

/// The menu bar as it looks, its pieces to move and take out, ready-made sets, the colour, and a gallery to add from.
struct MenuBarPage: View {
    @ObservedObject var store: PreferencesStore
    let coordinator: MetricsCoordinator
    let state: SettingsFeed.State
    @ObservedObject var navigation: SettingsNavigationModel
    /// Beside a notch macOS hides what does not fit. Nobody can tell which items those are.
    var hasNotch = NSScreen.screens.contains { $0.safeAreaInsets.top > 0 }

    @StateObject private var sight = PreviewSight()
    @Environment(\.colorScheme) private var colorScheme
    /// Nil until chosen: like the window.
    @State private var isDesktopDark: Bool?
    @State private var category = MetricCategory.cpu
    @State private var width: CGFloat = 0
    @State private var asksFor: MenuBarPreset?
    @State private var replaced: Replaced?

    /// What a preset took away.
    struct Replaced: Equatable {
        let preset: MenuBarPreset
        let before: [MenuBarItemConfig]
        let after: [MenuBarItemConfig]
    }

    private var layout: MenuBarLayout { MenuBarLayout(store: store) }

    var body: some View {
        SettingsPage(navigation: navigation) {
            PageTitle("Your menu bar")
            Text(Self.hint(width: layout.shown.isEmpty ? nil : width, hasNotch: hasNotch))
                .cutaway(Cutaway.Typography.settingsSearch).lineSpacing(3).foregroundStyle(settingsColors.secondTextOnLight)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .frame(minHeight: 24, alignment: .bottom)
            stage.padding(.top, 18)
            SettingsCard {
                SentenceRow(note: Self.colorNote(store.menuBarAppearance), options: [.menuBarColor]) {
                    SentenceText("Color them", isSpoken: false)
                    PillMenu("Color of the pieces", selection: $store.menuBarAppearance, options: [
                        .init(.monochrome, "to match the menu bar"), .init(.statusTint, "only when needed"), .init(.categoryColor, "always"),
                    ])
                }
            }
            .padding(.top, 10)
            GroupTitle("Add more", top: 20).background { OptionLight(options: [.addWidgets]) }
            categories
            WidgetGallery(
                store: store, coordinator: coordinator, sight: sight, category: shownCategory, hasBattery: state.hasBattery)
                .id(shownCategory)
                .padding(.top, 14)
            SettingsButton("More for \(shownCategory.sentenceName(hasBattery: state.hasBattery))…") { navigation.select(.category(shownCategory)) }
                .padding(.vertical, 14)
        }
        .background(WindowSight { sight.isSeen.send($0) })
        .confirmationDialog(
            "Replace your pieces with \(asksFor?.title ?? "")?", isPresented: Binding(get: { asksFor != nil }, set: { if !$0 { asksFor = nil } }),
            titleVisibility: .visible, presenting: asksFor
        ) { preset in
            Button("Use \(preset.title)") { use(preset) }
            Button("Cancel", role: .cancel) {}
        } message: { preset in
            Text("\(preset.summary) You can undo it afterwards.")
        }
        .onChange(of: store.menuBarItems) { items in
            // After another change, going back would undo that one too.
            if let replaced, !MenuBarLayout.isSame(items, replaced.after) { self.replaced = nil }
        }
    }

    private var shownCategory: MetricCategory { category == .fan && !state.hasFans ? .cpu : category }

    static func hint(width: CGFloat?, hasNotch: Bool) -> String {
        let move = "Drag a piece to move it. Press × to take it out."
        guard let width, width > 0 else { return move }
        let size = "Together they are \(Int(width.rounded())) points wide."
        return "\(move) \(size)" + (hasNotch ? "\nIf the bar is full, macOS hides items beside the notch. iStats cannot see which." : "")
    }

    static func colorNote(_ appearance: MenuBarAppearance) -> String {
        switch appearance {
        case .monochrome: return "To match the menu bar: always the color of its text."
        case .statusTint: return "Only when needed: amber or red as soon as a value needs attention."
        case .categoryColor: return "Always: each piece in the color of its part, and amber or red when a value needs attention."
        }
    }

    // MARK: - The preview

    private var stage: some View {
        let isDark = isDesktopDark ?? (colorScheme == .dark)
        return VStack(alignment: .leading, spacing: 14) {
            DesktopPreview(
                isDark: isDark, pieces: layout.shown, isPaused: store.isSamplingPaused, hasBattery: state.hasBattery, store: store,
                coordinator: coordinator, sight: sight)
            if store.isSamplingPaused {
                StageNote("Paused, so the menu bar shows one small icon.", button: "Resume") { coordinator.resumeSampling() }
            }
            MenuBarPieces(
                shown: layout.shown, waiting: layout.waiting, hasBattery: state.hasBattery, store: store, coordinator: coordinator, sight: sight,
                open: { navigation.select(.category($0)) })
                .onPreferenceChange(PieceWidth.self) { width in
                    MainActor.assumeIsolated { self.width = width }
                }
            if !layout.waiting.isEmpty {
                Text("The faded ones belong to parts you do not watch. They return with them.")
                    .cutaway(Cutaway.Typography.body).foregroundStyle(Color(CutawayPalette.stageText))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    desktops(isDark)
                    Spacer(minLength: 12)
                    presets
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) { desktops(isDark) }
                    HStack(spacing: 6) { presets }
                }
            }
            .background { OptionLight(options: [.menuBarPresets]) }
            if let replaced {
                StageNote("\(replaced.preset.title) replaced your pieces.", button: "Undo") {
                    layout.arrange(replaced.before)
                    self.replaced = nil
                }
            }
        }
        .padding(EdgeInsets(top: 16, leading: 18, bottom: 14, trailing: 18))
        .background(SlantedFill(
            colors: CutawayPalette.menuBarStage(dark: colorScheme == .dark), degrees: 150, radius: Cutaway.Radius.settingsCard))
        .background { OptionLight(options: [.yourWidgets], radius: Cutaway.Radius.settingsCard) }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func desktops(_ isDark: Bool) -> some View {
        StageLabel("Desktop")
        StageButton("Light", spoken: "Light desktop", isSelected: !isDark) { isDesktopDark = false }
        StageButton("Dark", spoken: "Dark desktop", isSelected: isDark) { isDesktopDark = true }
    }

    @ViewBuilder
    private var presets: some View {
        let current = layout.preset(hasBattery: state.hasBattery, hasFans: state.hasFans)
        StageLabel("Start from")
        ForEach(MenuBarPreset.allCases) { preset in
            StageButton(preset.title, spoken: "Start from \(preset.title)", isSelected: preset == current) {
                guard preset != current else { return }
                if layout.needsToAsk(hasBattery: state.hasBattery, hasFans: state.hasFans) { asksFor = preset } else { use(preset) }
            }
            .help(preset.summary)
        }
    }

    private func use(_ preset: MenuBarPreset) {
        let before = store.menuBarItems, after = preset.configs(hasBattery: state.hasBattery, hasFans: state.hasFans)
        replaced = before.isEmpty ? nil : Replaced(preset: preset, before: before, after: after)
        layout.arrange(after)
    }

    // MARK: - The gallery

    private var categories: some View {
        HStack(spacing: 11) {
            ForEach(BottomBarReading.order.filter { $0 != .fan || state.hasFans }) { category in
                let isSelected = category == shownCategory, name = category.displayName(hasBattery: state.hasBattery)
                Button { self.category = category } label: {
                    SettingsMapContent.icon(category, state.hasBattery).view(.categoryTile)
                        .foregroundStyle(Color(PaletteContrast.white))
                        .frame(width: Cutaway.SettingsSize.categoryTile, height: Cutaway.SettingsSize.categoryTile)
                        .background(RoundedRectangle(cornerRadius: Cutaway.Radius.categoryTile, style: .circular).fill(category.widgetFill()))
                        .overlay {
                            if isSelected {
                                let ring = RoundedRectangle(cornerRadius: Cutaway.Radius.categoryTile + 4, style: .circular)
                                ring.strokeBorder(settingsColors.text, lineWidth: 2).padding(-4)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityLabel(name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Category")
    }
}

// MARK: - On the dark card

private struct StageLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).cutaway(Cutaway.Typography.body).foregroundStyle(Color(CutawayPalette.stageText)).fixedSize().accessibilityHidden(true)
    }
}

private struct StageButton: View {
    let title: String
    let spoken: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    init(_ title: String, spoken: String, isSelected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.spoken = spoken
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).cutaway(Cutaway.Typography.bodyStrong).lineLimit(1).fixedSize()
                .foregroundStyle(Color(isSelected ? CutawayPalette.stageSelectedText : PaletteContrast.white))
                .padding(.horizontal, 12.5)
                .frame(height: Cutaway.SettingsSize.stageButton)
                .background(Capsule(style: .circular).fill(Color(isSelected ? PaletteContrast.white : CutawayPalette.stageButton)))
                .overlay { if isHovered, !isSelected { Capsule(style: .circular).fill(Color(CutawayPalette.stageButton)) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct StageNote: View {
    let text: String
    let button: String
    let action: () -> Void

    init(_ text: String, button: String, action: @escaping () -> Void) {
        self.text = text
        self.button = button
        self.action = action
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(text).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(Color(PaletteContrast.white)).fixedSize(horizontal: false, vertical: true)
            StageButton(button, spoken: button, action: action)
        }
    }
}

/// The right end of the menu bar over a desktop. Every widget is as large as the real one and has the same room around it.
private struct DesktopPreview: View {
    let isDark: Bool
    let pieces: [MenuBarItemConfig]
    let isPaused: Bool
    let hasBattery: Bool
    let store: PreferencesStore
    let coordinator: MetricsCoordinator
    let sight: PreviewSight

    var body: some View {
        let desktop = CutawayPalette.desktop(dark: isDark)
        VStack(spacing: 0) {
            // What is not ours goes first when there is little room. After that the bar scrolls.
            ViewThatFits(in: .horizontal) {
                bar(date: true, search: true)
                bar(date: false, search: true)
                bar(date: false, search: false)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) { bar(date: false, search: false).id(0) }
                        .onAppear { proxy.scrollTo(0, anchor: .trailing) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .frame(height: Cutaway.SettingsSize.menuBar)
            .background(Color(CutawayPalette.desktopBar(dark: isDark)))
            Spacer(minLength: 0)
        }
        .frame(height: Cutaway.SettingsSize.desktop)
        .background(SlantedFill(colors: desktop.map(\.color), degrees: 115, radius: 0, places: desktop.map(\.position)))
        .clipShape(RoundedRectangle(cornerRadius: Cutaway.Radius.desktop, style: .circular))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("How your menu bar looks on a \(isDark ? "dark" : "light") desktop")
        .accessibilityValue(isPaused || pieces.isEmpty ? "One iStats icon" : pieces.map { $0.spokenName(hasBattery: hasBattery) }.joined(separator: "; "))
    }

    private func bar(date: Bool, search: Bool) -> some View {
        HStack(spacing: 0) {
            if isPaused || pieces.isEmpty {
                IStatsIcon().padding(.horizontal, LiveWidget.barPadding / 2)
            } else {
                ForEach(pieces) { piece in
                    LiveWidget(
                        config: piece, look: .menuBar(isDark: isDark), hasBattery: hasBattery, store: store, coordinator: coordinator, sight: sight)
                        .padding(.horizontal, LiveWidget.barPadding / 2)
                }
            }
            if search { PartIcon.search.view(.menuBarSearch).padding(.leading, 6) }
            TimelineView(.everyMinute) { now in
                Text(Self.clock(now.date, withDate: date)).cutaway(Cutaway.Typography.bodyNumber).lineLimit(1).fixedSize()
            }
            .padding(.leading, 13)
        }
        .foregroundStyle(Color(CutawayPalette.desktopText(dark: isDark)))
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .fixedSize()
    }

    static func clock(_ date: Date, withDate: Bool) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return withDate ? "\(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))  \(time)" : time
    }
}

/// What the menu bar shows without widgets, and while everything is paused: the picture `MenuBarController` uses.
struct IStatsIcon: View {
    static let image: NSImage = {
        let image = NSImage(systemSymbolName: "gauge.with.dots.needle.bottom.50percent", accessibilityDescription: nil) ?? NSImage()
        image.isTemplate = true
        return image
    }()
    var body: some View { Image(nsImage: Self.image).renderingMode(.template) }
}
