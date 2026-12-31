import Combine
import SwiftUI
import iStatsCore

/// Follows the app readings and nothing else, and keeps the order of the table.
@MainActor
final class AppTableFeed: ObservableObject {
    @Published private(set) var order: AppTableOrder
    /// Nil until the first reading.
    @Published private(set) var skippedCount: Int?
    private(set) var negligibleCount = 0

    private var subscription: AnyCancellable?
    private var latest: ProcessSample?
    private var isSeen = true

    init(reading: AppReading, coordinator: MetricsCoordinator) {
        order = AppTableOrder(reading: reading)
        subscription = coordinator.$latestProcesses.sink { [weak self] in
            self?.latest = $0?.value
            self?.update()
        }
    }

    /// While nobody can see the panel it does nothing, and catches up at once afterwards.
    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        update()
    }

    func sort(by reading: AppReading) { order.sort(by: reading) }

    func hold(_ isHeld: Bool) { if isHeld != order.isHeld { order.hold(isHeld) } }

    private func update() {
        guard isSeen, let latest else { return }
        negligibleCount = latest.negligibleAppCount
        order.show(latest.apps)
        if skippedCount != latest.skippedCount { skippedCount = latest.skippedCount }
    }
}

/// Every app with its five readings (the board `A-CPU-Apps`). A click on a row opens the app card.
struct AppTable: View {
    let destination: PanelDestination
    let moment: PictureStage.Moment
    private let coordinator: MetricsCoordinator
    @ObservedObject private var preferences: PreferencesStore
    @StateObject private var feed: AppTableFeed
    @State private var query: String
    @FocusState private var isSearching: Bool
    @Environment(\.openedApp) private var openedApp

    init(
        destination: PanelDestination, moment: PictureStage.Moment = .live, query: String = "", coordinator: MetricsCoordinator,
        preferences: PreferencesStore
    ) {
        self.destination = destination
        self.moment = moment
        self.coordinator = coordinator
        self.preferences = preferences
        _query = State(initialValue: query)
        _feed = StateObject(wrappedValue: AppTableFeed(reading: AppReading(for: destination), coordinator: coordinator))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchField.padding(.top, 2)
            table.padding(.top, Cutaway.Space.cardGap)
            footnote
        }
        // Old readings lose most of their colour (`pauseInit` in `part5.js`).
        .saturation(moment == .paused ? CutawayPalette.pausedCardSaturation : 1)
        .background(WindowSight { feed.setSeen($0) })
        .onAppear {
            coordinator.startProcessDemand()
            AppIconCache.shared.startDemand()
        }
        .onDisappear {
            AppIconCache.shared.stopDemand()
            coordinator.stopProcessDemand()
        }
        // Otherwise Esc would go to the field instead of closing the card.
        .onChange(of: openedApp) { if $0 != nil { isSearching = false } }
    }

    private var searchField: some View {
        let colors = Cutaway.colors(for: destination)
        return HStack(spacing: 10) {
            PartIcon.search.view(.search)
            TextField("", text: $query)
                // The field draws its own prompt in the colour of its text.
                .background(alignment: .leading) {
                    if query.isEmpty {
                        Text("Find an app").cutaway(Cutaway.Typography.body).foregroundStyle(colors.controlText).fixedSize()
                            .accessibilityHidden(true)
                    }
                }
                .textFieldStyle(.plain).font(Cutaway.Typography.body.font).foregroundStyle(colors.text).focused($isSearching)
                // Esc clears the field first and then leaves it. The next one closes the panel.
                .onExitCommand { if query.isEmpty { isSearching = false } else { query = "" } }
                .accessibilityLabel("Find an app")
        }
        .foregroundStyle(colors.controlText)
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(Capsule(style: .circular).fill(colors.controlFill))
        .contentShape(Capsule())
        .onTapGesture { isSearching = true }
    }

    private var table: some View {
        let colors = Cutaway.colors(for: destination)
        let rows = feed.order.rows(matching: query)
        return VStack(alignment: .leading, spacing: 0) {
            headings
            if feed.skippedCount == nil {
                message(moment == .paused ? "Paused before the apps were read." : "Reading the apps…")
            } else if rows.isEmpty {
                message(feed.negligibleCount == 0 || query.isEmpty
                    ? "No running app has that name."
                    : "No app in this list has that name. \(feed.negligibleCount) more use next to nothing.")
            }
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    AppTableRow(
                        app: .init(row, order: feed.order, standard: preferences.byteUnitStandard), destination: destination,
                        isSelected: row.id == openedApp
                    ).equatable()
                }
            }
            .padding(.top, 3)
        }
        .foregroundStyle(colors.text)
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 11, trailing: 12))
        .background(CardGround(destination: destination, radius: Cutaway.Radius.card))
        .contentShape(Rectangle())
        // Nothing may move under the pointer.
        .onHover { feed.hold($0) }
    }

    private var headings: some View {
        let colors = Cutaway.colors(for: destination)
        return HStack(spacing: AppColumns.gap) {
            Text("Apps").cutaway(Cutaway.Typography.cardTitle).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            ForEach(AppColumns.all, id: \.reading) { column in
                let isSelected = column.reading == feed.order.reading
                Button { feed.sort(by: column.reading) } label: {
                    Text(column.title).cutaway(Cutaway.Typography.smallStrong)
                        .foregroundStyle(isSelected ? colors.text : colors.secondTextOnCard)
                        .fixedSize()
                        .frame(width: column.width, height: 28, alignment: .trailing)
                        .overlay(alignment: .bottom) {
                            if isSelected { Capsule().fill(colors.accent).frame(height: 2).padding(.bottom, 1) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(column.reading == .processorPower ? "Power of the processor, without graphics" : "Sort by \(column.title)")
                .accessibilityLabel("Sort by \(column.title)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(height: 30)
    }

    private func message(_ text: String) -> some View {
        Text(text).cutaway(Cutaway.Typography.body).fixedSize(horizontal: false, vertical: true).padding(.vertical, 13)
    }

    private var footnote: some View {
        let unit = preferences.byteUnitStandard == .si ? "MB" : "MiB"
        var text = "Helpers are counted with their app. Disk is in \(unit) a second."
        switch feed.skippedCount ?? 0 {
        case 0: break
        case 1: text += "\n1 system process keeps its numbers private."
        case let count: text += "\n\(count) system processes keep their numbers private."
        }
        return Text(text).cutaway(Cutaway.Typography.small).lineSpacing(2)
            .foregroundStyle(Cutaway.colors(for: destination).secondTextOnLight)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 0, trailing: 14))
    }
}

/// The five columns, with the widths of the board.
enum AppColumns {
    static let gap: CGFloat = 3
    static let all: [(reading: AppReading, title: String, width: CGFloat)] = [
        (.cpu, "CPU", 44), (.memory, "Memory", 53), (.graphics, "GPU", 38), (.disk, "Disk", 47), (.processorPower, "Power", 48),
    ]
}

private struct AppTableRow: View, Equatable {
    /// What a row shows, as text, so that a change too small to see draws nothing.
    struct Shown: Equatable {
        let key: String
        let name: String
        let path: String?
        let isSystem: Bool
        /// In the order of the columns.
        let values: [String]
        let sorted: AppReading
        /// How much of the sorted cell is filled, in points.
        let fill: CGFloat
        let isGone: Bool

        init(_ row: AppTableOrder.Row, order: AppTableOrder, standard: Units.ByteUnitStandard) {
            let app = row.app
            key = row.id
            name = app.name
            path = app.appPath
            isSystem = app.owner == .system
            values = AppColumns.all.map {
                row.isGone ? "—" : AppText.value($0.reading.value(of: app), of: $0.reading, standard: standard, width: .column)
            }
            sorted = order.reading
            isGone = row.isGone
            let value = order.reading.value(of: app), width = AppColumns.all.first { $0.reading == order.reading }?.width ?? 0
            // At least 4%, so that a small share can be seen. No use has no fill.
            fill = row.isGone || value <= 0 || order.largest <= 0
                ? 0 : (max(0.04, min(1, value / order.largest)) * width * 2).rounded() / 2
        }
    }

    let app: Shown
    let destination: PanelDestination
    let isSelected: Bool

    @Environment(\.openApp) private var openApp
    @Environment(\.colorScheme) private var colorScheme
    @State private var isPointedAt = false

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.app == b.app && a.destination == b.destination && a.isSelected == b.isSelected
    }

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        Button { openApp(app.key) } label: {
            HStack(spacing: AppColumns.gap) {
                HStack(spacing: 8) {
                    AppIcon(path: app.path, isSystem: app.isSystem)
                    Text(app.name).cutaway(Cutaway.Typography.body).foregroundStyle(colors.text).lineLimit(1).truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(AppColumns.all.enumerated()), id: \.offset) { index, column in
                    let isSorted = column.reading == app.sorted
                    Text(app.values[index])
                        .cutaway(isSorted ? Cutaway.Typography.smallNumberStrong : Cutaway.Typography.smallNumber)
                        .foregroundStyle(isSorted ? colors.text : colors.secondTextOnCard)
                        .lineLimit(1).minimumScaleFactor(0.92)
                        .padding(.trailing, 3)
                        .frame(width: column.width, height: 24, alignment: .trailing)
                        .background(alignment: .leading) {
                            if isSorted, app.fill > 0 {
                                Color(CutawayPalette.appShare(for: destination, dark: colorScheme == .dark)).frame(width: app.fill)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .circular))
                }
            }
            .opacity(app.isGone ? 0.5 : 1)
            .padding(.horizontal, 6)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 9, style: .circular).fill(isPointedAt || isSelected ? colors.track : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -6)
        .onHover { isPointedAt = $0 }
        .help(app.name)
        .accessibilityLabel(spoken)
        .accessibilityHint("Shows details")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var spoken: String {
        guard !app.isGone else { return "\(app.name), quit or using next to nothing" }
        return ([app.name] + zip(AppColumns.all, app.values).map { column, value in
            "\(column.title) \(value.replacingOccurrences(of: " M", with: " megabytes a second", options: [.anchored, .backwards]))"
        }).joined(separator: ", ")
    }
}

// MARK: - Icons

/// An app's icon, or a plain tile for a process outside an app. Every row has one, so that names line up.
struct AppIcon: View {
    /// Icons for rows that are not one app.
    enum Plain { case tool, macOS, everythingElse }

    let path: String?
    var plain = Plain.tool
    /// The size of the visible icon. The picture from macOS has a clear edge around it.
    var side: CGFloat = 22

    @State private var image: CGImage?
    @Environment(\.displayScale) private var displayScale

    init(path: String?, isSystem: Bool, side: CGFloat = 22) {
        self.path = path
        self.plain = isSystem ? .macOS : .tool
        self.side = side
    }

    init(_ plain: Plain, side: CGFloat = 22) {
        path = nil
        self.plain = plain
        self.side = side
    }

    var body: some View {
        Group {
            if let path {
                let isLarge = side > 22
                let shown = image ?? (isLarge ? nil : AppIconCache.shared.loadedIcon(for: path))
                ZStack {
                    if let shown {
                        Image(decorative: shown, scale: 1).resizable().interpolation(.high)
                            .frame(width: side * Self.edge, height: side * Self.edge)
                    }
                }
                .task(id: path) {
                    image = isLarge
                        ? await AppIconCache.largeIcon(for: path, pixels: Int(side * Self.edge * 2))
                        : await AppIconCache.shared.icon(for: path)
                }
            } else {
                ZStack {
                    if let tile = Self.tile { Image(decorative: tile, scale: 1).resizable().interpolation(.high) }
                    Group {
                        switch plain {
                        case .macOS: PartIcon.macOS.view(.onTile(side: side))
                        case .everythingElse: PartIcon.everythingElse.view(.onTile(side: side))
                        // The boards have no command line tool.
                        case .tool: Image(systemName: "terminal").font((side > 30 ? Cutaway.Typography.mainUnit : Cutaway.Typography.headerIcon).font)
                        }
                    }
                    .foregroundStyle(Color(PaletteContrast.white))
                }
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    /// 26 pt for a visible icon of 22 pt, the size `AppIconCache` keeps.
    private static let edge: CGFloat = 26 / 22

    /// The grey tile of the boards (`ICO.macOS` in `appdata.js`).
    private static let tile: CGImage? = Painter.image(size: CGSize(width: 48, height: 48), scale: 2, isDark: false, isOpaque: false) {
        $0.fillDown(Painter.rounded(CGRect(origin: .zero, size: $0.size), 12), CutawayPalette.plainAppIcon)
    }
}

// MARK: - Opening the card

private struct OpenAppKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (String) -> Void = { _ in }
}

private struct OpenedAppKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// Opens the card of an app over the panel. Takes its `AppUsage.id`, as in charts and `AppHistory`, or its `key`.
    /// The frame supplies it, so a row in any panel needs only `@Environment(\.openApp)`.
    var openApp: @MainActor @Sendable (String) -> Void {
        get { self[OpenAppKey.self] }
        set { self[OpenAppKey.self] = newValue }
    }

    /// `AppUsage.key` of the app whose card is open.
    var openedApp: String? {
        get { self[OpenedAppKey.self] }
        set { self[OpenedAppKey.self] = newValue }
    }
}
