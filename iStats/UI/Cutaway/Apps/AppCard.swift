import AppKit
import Combine
import SwiftUI
import iStatsCore

/// The app card of one panel: which app it shows, and quitting that app (ADR 0019).
///
/// It publishes only that a card opened or closed. What the card shows is apart from that, so a new reading does not
/// draw the panel behind the card again.
@MainActor
final class AppCardModel: ObservableObject {
    @MainActor
    final class Content: ObservableObject {
        @Published fileprivate(set) var shown: Shown?
        /// Force Quit was clicked and waits for a second click.
        @Published fileprivate(set) var asksToForce = false
        @Published fileprivate(set) var report: AppQuitter.Report?
        @Published fileprivate(set) var canForceQuit = false

        /// For pictures: no app has to be asked.
        func showForTesting(report: AppQuitter.Report?, canForceQuit: Bool, asksToForce: Bool) {
            (self.report, self.canForceQuit, self.asksToForce) = (report, canForceQuit, asksToForce)
        }
    }

    struct Shown: Equatable {
        let key: String
        let name: String
        let path: String?
        /// The last reading. Nil for an app that is only in the history.
        let app: AppUsage?
        /// False if the app is not in the latest reading: it quit, or uses next to nothing.
        let isListed: Bool
        let history: AppHistory.App?
        let refusal: AppQuitPolicy.Refusal?
        let verdict: String
        /// The time of the reading.
        let date: Date
    }

    /// One running copy. An app that was started again has another.
    private struct Copy: Hashable {
        let pid: Int32
        let start: Date?

        init(_ app: AppUsage) {
            pid = app.mainPID
            start = app.startDate
        }
    }

    /// `AppUsage.key` of the app on the card.
    @Published private(set) var openedKey: String?
    let content = Content()

    private let coordinator: MetricsCoordinator
    private let quitter: AppQuitter
    private let ownPID: Int32
    private var subscription: AnyCancellable?
    private var isSeen = true
    /// Kept while the panel is open, so a card that is closed and opened again still says what happened.
    private var reports: [Copy: AppQuitter.Report] = [:]
    private var requests: [Copy: Task<Void, Never>] = [:]

    init(
        coordinator: MetricsCoordinator, quitter: AppQuitter = .shared, ownPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) {
        self.coordinator = coordinator
        self.quitter = quitter
        self.ownPID = ownPID
    }

    deinit { requests.values.forEach { $0.cancel() } }

    // MARK: - Opening

    /// - Parameter name: `AppUsage.key` or `AppUsage.id`. Nothing happens if iStats knows no such app.
    func open(_ name: String) {
        guard let key = key(of: name) else { return }
        content.asksToForce = false
        content.shown = nil
        openedKey = key
        subscription = coordinator.$latestProcesses.sink { [weak self] in self?.show($0) }
    }

    func close() {
        subscription = nil
        openedKey = nil
        content.asksToForce = false
    }

    /// Esc: first the question about Force Quit, then the card.
    func escape() {
        if content.asksToForce { content.asksToForce = false } else { close() }
    }

    func setSeen(_ seen: Bool) {
        guard seen != isSeen else { return }
        isSeen = seen
        if openedKey != nil { show(coordinator.latestProcesses) }
    }

    private func key(of name: String) -> String? {
        let apps = coordinator.latestProcesses?.value.apps ?? []
        return apps.first { $0.key == name }?.key ?? apps.first { $0.id == name }?.key
            ?? coordinator.appHistory.apps.first { $0.id == name || $0.appPath == name }.map { $0.appPath ?? $0.id }
    }

    private func show(_ sample: Sample<ProcessSample>?) {
        guard isSeen || content.shown == nil, let key = openedKey else { return }
        let date = sample?.timestamp ?? Date()
        let listed = sample?.value.apps.first { $0.key == key }
        let app = listed ?? content.shown?.app
        let history = coordinator.appHistory.apps.first { ($0.appPath ?? $0.id) == key }
        guard let name = app?.name ?? history?.name else { return close() }

        let verdict: String
        if let listed, let sample {
            let pids = Set(listed.parts.map(\.pid))
            verdict = PanelSentences.app(
                listed, history: history, keepsAwake: sample.value.sleepBlockers.contains { pids.contains($0.pid) },
                isTopGraphics: !sample.value.apps.contains { $0.gpuPercent > listed.gpuPercent }, at: date)
        } else {
            verdict = "It has quit, or uses next to nothing now."
        }
        content.shown = Shown(
            key: key, name: name, path: app?.appPath ?? history?.appPath, app: app, isListed: listed != nil, history: history,
            refusal: app.flatMap { AppQuitPolicy.refusal(for: $0, ownPID: ownPID) }, verdict: verdict, date: date)
        refreshRequest()
    }

    // MARK: - Quitting

    /// The Quit button. The app can still ask about unsaved work or stay open.
    func quit() { request(isForced: false) }

    /// The Force Quit button. Only asks; `confirmForceQuit` is the second click.
    func askToForceQuit() {
        if content.canForceQuit { content.asksToForce = true }
    }

    func confirmForceQuit() {
        guard content.asksToForce else { return }
        content.asksToForce = false
        request(isForced: true)
    }

    private func request(isForced: Bool) {
        // Exactly the running copy that the card shows.
        guard let app = content.shown?.app else { return }
        let copy = Copy(app)
        guard isForced || requests[copy] == nil else { return }
        requests[copy]?.cancel()
        requests[copy] = Task { [weak self, quitter] in
            let note = { (report: AppQuitter.Report) in
                // A request that was replaced has nothing more to say.
                if !Task.isCancelled { self?.reports[copy] = report }
                self?.refreshRequest()
            }
            if isForced { await quitter.forceQuit(app, report: note) } else { await quitter.quit(app, report: note) }
            if !Task.isCancelled { self?.requests[copy] = nil }
        }
    }

    private func refreshRequest() {
        let app = content.shown?.app
        let report = app.flatMap { reports[Copy($0)] }
        if content.report != report { content.report = report }
        let canForce = app.map(quitter.canForceQuit) ?? false
        if content.canForceQuit != canForce { content.canForceQuit = canForce }
        if !canForce, content.asksToForce { content.asksToForce = false }
    }
}

/// What the card says and offers about quitting.
struct AppQuitOffer: Equatable {
    enum Button: Equatable { case quit, forceQuit }

    /// Nil if the app cannot be quit or has quit.
    let button: Button?
    let isWaiting: Bool
    let sentence: String?

    init(
        name: String, hasReading: Bool, refusal: AppQuitPolicy.Refusal?, report: AppQuitter.Report?, canForceQuit: Bool,
        isOptionDown: Bool
    ) {
        guard hasReading else { (button, isWaiting, sentence) = (nil, false, nil); return }
        if let refusal { (button, isWaiting, sentence) = (nil, false, refusal.sentence); return }
        let said = report?.sentence(appName: name)
        switch report {
        case .hasQuit, .refused(.noLongerRunning), .refused(.notAllowed): (button, isWaiting, sentence) = (nil, false, said)
        default:
            button = isOptionDown && canForceQuit ? .forceQuit : .quit
            isWaiting = report == .asked
            if report == .stillOpen {
                sentence = "\(name) is still open. It may be asking about unsaved work. Hold Option to force it to quit."
            } else if isOptionDown, !canForceQuit, said == nil {
                sentence = "Ask \(name) to quit first. After that you can force it."
            } else {
                sentence = said
            }
        }
    }
}

/// One app, up close (the board `A-CPU-Detail`). It lies over the panel and rises from its lower edge.
struct AppCard: View {
    let destination: PanelDestination
    /// The room above the card stays free for the panel's header.
    let maxHeight: CGFloat
    let model: AppCardModel
    @ObservedObject var content: AppCardModel.Content
    let coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    let showInFinder: (String) -> Void
    let openActivityMonitor: () -> Void

    @State private var showsAllParts = false
    @State private var isOptionDown = false
    @State private var keyMonitor: Any?
    @AccessibilityFocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    /// More kinds of processes than this are folded away.
    private static let foldedParts = 3

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        VStack(alignment: .leading, spacing: 0) {
            if let shown = content.shown {
                header(shown)
                // On a low screen the middle scrolls, and name and buttons stay.
                ViewThatFits(in: .vertical) {
                    details(shown)
                    ScrollView(.vertical, showsIndicators: false) { details(shown) }
                }
                actions(shown).padding(.top, 14)
            }
        }
        .foregroundStyle(colors.text)
        .padding(EdgeInsets(top: 18, leading: 20, bottom: 20, trailing: 20))
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(maxHeight: maxHeight, alignment: .bottom)
        .fixedSize(horizontal: false, vertical: true)
        .background(SheetGround(color: colors.solidCard))
        .contentShape(Rectangle())
        .background(WindowSight { model.setSeen($0) })
        .onAppear(perform: start)
        .onDisappear(perform: stop)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("App details")
        .accessibilityAddTraits(.isModal)
    }

    private func start() {
        coordinator.startProcessDemand()
        isOptionDown = NSEvent.modifierFlags.contains(.option)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            isOptionDown = event.modifierFlags.contains(.option)
            return event
        }
        isFocused = true
    }

    private func stop() {
        coordinator.stopProcessDemand()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    // MARK: - Parts

    private func header(_ shown: AppCardModel.Shown) -> some View {
        let colors = Cutaway.colors(for: destination)
        return HStack(spacing: 13) {
            AppIcon(path: shown.path, isSystem: shown.app?.owner == .system, side: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(shown.name).cutaway(Cutaway.Typography.appName).lineLimit(1).frame(height: 25)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($isFocused)
                if let app = shown.app {
                    Text(AppText.subtitle(of: app, refusal: shown.refusal, at: shown.date))
                        .cutaway(Cutaway.Typography.smallNumber).foregroundStyle(colors.secondTextOnCard).lineLimit(1).frame(height: 17)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: model.close) {
                Image(systemName: "xmark").font(Cutaway.Typography.headerIcon.font)
                    .frame(width: Cutaway.Size.headerButton, height: Cutaway.Size.headerButton)
                    .background(Circle().fill(colors.track)).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close  esc")
            .accessibilityLabel("Close details")
        }
        .frame(height: 48)
    }

    private func details(_ shown: AppCardModel.Shown) -> some View {
        let colors = Cutaway.colors(for: destination)
        return VStack(alignment: .leading, spacing: 0) {
            Text(shown.verdict).cutaway(Cutaway.Typography.appVerdict).frame(minHeight: 20)
                .fixedSize(horizontal: false, vertical: true).padding(EdgeInsets(top: 13, leading: 0, bottom: 6, trailing: 0))
            ForEach(AppColumns.all, id: \.reading) { column in
                AppReadingRow(
                    reading: column.reading, title: column.title,
                    value: shown.isListed ? shown.app.map { column.reading.value(of: $0) } : nil, history: shown.history,
                    date: shown.date, standard: preferences.byteUnitStandard, labelColor: colors.secondTextOnCard)
            }
            if let app = shown.app, shown.isListed { parts(app) }
        }
    }

    @ViewBuilder
    private func parts(_ app: AppUsage) -> some View {
        let colors = Cutaway.colors(for: destination)
        let reading = AppReading(for: destination)
        let groups = AppPartGroup.groups(of: app, by: reading)
        // One line that says "1 more" would take as much room as the process itself.
        let isFolded = !showsAllParts && groups.count > Self.foldedParts + 1
        Rectangle().fill(colors.hairline).frame(height: 1).padding(.top, 8)
        HStack {
            Text("What it is made of").cutaway(Cutaway.Typography.cardTitle).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(Self.share(reading)).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
        }
        .frame(height: 16)
        .padding(EdgeInsets(top: 12, leading: 0, bottom: 3, trailing: 0))
        let list = LazyVStack(spacing: 0) {
            ForEach(isFolded ? Array(groups.prefix(Self.foldedParts)) : groups) { group in
                partRow(group.title, reading, group.value)
            }
            if isFolded {
                let rest = groups.dropFirst(Self.foldedParts)
                Button { showsAllParts = true } label: {
                    partRow("\(rest.count) more", reading, rest.reduce(0) { $0 + $1.value }, isLink: true).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows every process")
            }
        }
        if showsAllParts, groups.count > 6 {
            ScrollView(.vertical) { list }.frame(height: 24 * 6)
        } else {
            list
        }
    }

    private func partRow(_ title: String, _ reading: AppReading, _ value: Double, isLink: Bool = false) -> some View {
        let colors = Cutaway.colors(for: destination)
        return HStack {
            Text(title).cutaway(isLink ? Cutaway.Typography.bodyMedium : Cutaway.Typography.body)
                .foregroundStyle(isLink ? colors.text : colors.secondTextOnCard).lineLimit(1).truncationMode(.middle)
            if isLink { Image(systemName: "chevron.down").font(Cutaway.Typography.smallest.font).accessibilityHidden(true) }
            Spacer(minLength: 12)
            Text(AppText.value(value, of: reading, standard: preferences.byteUnitStandard)).cutaway(Cutaway.Typography.appPartValue)
        }
        .frame(height: 24)
        .accessibilityElement(children: .combine)
    }

    static func share(_ reading: AppReading) -> String {
        switch reading {
        case .cpu: return "Share of CPU"
        case .memory: return "Share of memory"
        case .graphics: return "Share of GPU"
        case .disk: return "Share of disk use"
        case .processorPower: return "Share of power"
        }
    }

    // MARK: - Actions

    @ViewBuilder
    private func actions(_ shown: AppCardModel.Shown) -> some View {
        let colors = Cutaway.colors(for: destination)
        if content.asksToForce {
            VStack(alignment: .leading, spacing: 10) {
                Text("Force \(shown.name) to quit? Unsaved work is lost.").cutaway(Cutaway.Typography.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    pill("Cancel", colors.track, colors.text) { model.escape() }
                    // At the other side, so that a double click on the button before cannot reach it.
                    Spacer()
                    let warning = CutawayPalette.AlertStrip(dark: colorScheme == .dark)
                    pill("Force Quit", Color(warning.button), Color(warning.buttonText)) { model.confirmForceQuit() }
                }
            }
        } else {
            let offer = AppQuitOffer(
                name: shown.name, hasReading: shown.app != nil, refusal: shown.refusal, report: content.report,
                canForceQuit: content.canForceQuit, isOptionDown: isOptionDown)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    switch offer.button {
                    case .quit?:
                        pill("Quit", colors.button, colors.buttonText, inset: 19) { model.quit() }
                            .disabled(offer.isWaiting).opacity(offer.isWaiting ? 0.45 : 1)
                            .help(content.canForceQuit ? "Hold Option to force quit" : "Asks \(shown.name) to quit")
                            .accessibilityLabel("Quit \(shown.name)")
                    case .forceQuit?:
                        // The dots say that a question follows.
                        pill("Force Quit…", colors.button, colors.buttonText, inset: 19) { model.askToForceQuit() }
                            .accessibilityLabel("Force \(shown.name) to quit")
                    case nil: EmptyView()
                    }
                    if let path = shown.path {
                        pill("Show in Finder", colors.track, colors.text) { showInFinder(path) }
                    }
                    pill("Activity Monitor", colors.track, colors.text) { openActivityMonitor() }
                }
                if let sentence = offer.sentence {
                    Text(sentence).cutaway(Cutaway.Typography.small).lineSpacing(2).foregroundStyle(colors.secondTextOnCard)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func pill(
        _ title: String, _ fill: Color, _ text: Color, inset: CGFloat = 15, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title).cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(text).lineLimit(1).fixedSize()
                .padding(.horizontal, inset).frame(height: 34)
                .background(Capsule(style: .circular).fill(fill)).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The solid ground of a card that slides over the panel. Its shadow is one kept image, gone with the card.
private struct SheetGround: View {
    let color: Color
    @Environment(\.displayScale) private var displayScale
    @StateObject private var shadow = Shadow()

    private static let reach: CGFloat = 60

    @MainActor
    private final class Shadow: ObservableObject {
        private var image: CGImage?
        private var scale: CGFloat = 0

        func image(scale: CGFloat) -> CGImage? {
            if scale != self.scale || image == nil {
                self.scale = scale
                image = Painter.image(
                    size: CGSize(width: Cutaway.Size.panelWidth, height: reach + Cutaway.Radius.sheet), scale: scale, isDark: false,
                    isOpaque: false
                ) {
                    $0.sheetShadow(
                        above: CGRect(x: 0, y: reach, width: Cutaway.Size.panelWidth, height: 400), radius: Cutaway.Radius.sheet)
                }
            }
            return image
        }
    }

    var body: some View {
        UnevenRoundedRectangle(
            topLeadingRadius: Cutaway.Radius.sheet, topTrailingRadius: Cutaway.Radius.sheet, style: .circular
        )
        .fill(color)
        .background(alignment: .top) {
            KeptImage(image: shadow.image(scale: displayScale), scale: displayScale)
                .frame(width: Cutaway.Size.panelWidth, height: Self.reach + Cutaway.Radius.sheet)
                .offset(y: -Self.reach)
        }
        .accessibilityHidden(true)
    }
}

/// One reading of the app: its name, what it did over time, and its number now.
private struct AppReadingRow: View {
    let reading: AppReading
    let title: String
    /// Nil if the app is not in the latest reading.
    let value: Double?
    let history: AppHistory.App?
    let date: Date
    let standard: Units.ByteUnitStandard
    let labelColor: Color

    var body: some View {
        let trace = AppTrace(history: history, reading: reading, current: value, at: date)
        let text = value.map { AppText.value($0, of: reading, standard: standard) } ?? "—"
        HStack(spacing: 12) {
            Text(title).cutaway(Cutaway.Typography.body).foregroundStyle(labelColor).frame(width: 62, alignment: .leading)
            AppTraceLine(trace: trace)
                .stroke(Cutaway.colors(for: Self.panel(of: reading)).accent, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                .frame(height: 20)
            Text(text).cutaway(Cutaway.Typography.appValue).lineLimit(1).minimumScaleFactor(0.85).frame(width: 70, alignment: .trailing)
        }
        .frame(height: 31)
        .help("\(title) \(trace.spokenSpan)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value == nil ? "no reading" : text)
    }

    /// Each reading has the colour of its own panel.
    private static func panel(of reading: AppReading) -> PanelDestination {
        switch reading {
        case .cpu: return .category(.cpu)
        case .memory: return .category(.memory)
        case .graphics: return .category(.gpu)
        case .disk: return .category(.disk)
        case .processorPower: return .category(.power)
        }
    }
}

private struct AppTraceLine: Shape {
    let trace: AppTrace

    func path(in rect: CGRect) -> Path {
        let top = (trace.points.map(\.value).max() ?? 0) * 1.15, span = trace.end - trace.start
        var path = Path()
        guard span > 0 else { return path }
        // As on the board: 0 lies 1 pt above the lower edge, and the highest reading a little below the upper one.
        func place(_ point: LiveChartMath.Point2D) -> CGPoint {
            CGPoint(x: rect.minX + (point.x - trace.start) / span * rect.width,
                    y: rect.maxY - 1 - (top > 0 ? point.y / top : 0) * (rect.height - 2))
        }
        let curve = SmoothCurve(points: trace.points, longestGap: SmoothCurve.longestGap(interval: trace.interval))
        for run in curve.runs {
            guard let first = run.points.first else { continue }
            path.move(to: place(.init(x: first.timestamp, y: first.value)))
            if run.segments.isEmpty { path.addLine(to: place(.init(x: first.timestamp, y: first.value))) }
            for part in run.segments { path.addCurve(to: place(part.end), control1: place(part.control1), control2: place(part.control2)) }
        }
        return path
    }
}
