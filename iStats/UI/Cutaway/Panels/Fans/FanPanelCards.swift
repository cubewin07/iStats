import SwiftUI
import iStatsCore

/// The Fans picture on real readings, or that of a Mac without fans.
struct FanPanelPicture: View {
    let stage: PictureStage
    private let coordinator: MetricsCoordinator
    @StateObject private var feed: FanFeed
    @StateObject private var heat: TemperatureFeed
    /// Kept, not watched: only the pointer of the picture and its words follow it.
    @State private var pointer = ChartScrub()

    init(stage: PictureStage, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.stage = stage
        self.coordinator = coordinator
        _feed = StateObject(wrappedValue: FanFeed(coordinator: coordinator, preferences: preferences))
        _heat = StateObject(wrappedValue: TemperatureFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        Group {
            if feed.isFanless {
                FanlessPicture(reading: heat.shown.reading, mac: heat.shown.mac, unit: heat.shown.unit, stage: stage)
            } else {
                FanPicture(reading: feed.reading, unit: feed.unit, stage: stage, pointer: pointer)
                    // Names the app that made it loud.
                    .onAppear { coordinator.startProcessDemand() }
                    .onDisappear { coordinator.stopProcessDemand() }
            }
        }
        .background(WindowSight {
            feed.setSeen($0)
            heat.setSeen($0 && feed.isFanless)
        })
        .onAppear { heat.setSeen(feed.isFanless) }
        .onChange(of: feed.isFanless) { heat.setSeen($0) }
    }
}

/// The cards of the Fans panel on its own two tabs, Now and Details, and the only card of a Mac without fans.
struct FanPanelCards: View {
    static let destination = PanelDestination.category(.fan)

    let tab: PopoverTab
    let moment: PictureStage.Moment
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        Group {
            if FanFeed.isFanless(coordinator) {
                InsteadOfFans(coordinator: coordinator, preferences: preferences)
            } else if tab == .detail {
                FanDetails(coordinator: coordinator)
            } else {
                FansNow(moment: moment, coordinator: coordinator)
            }
        }
        .environment(\.isChartPaused, moment == .paused)
    }
}

/// One ring per fan, and the processor power of the apps (`A-Fans`).
struct FansNow: View {
    let moment: PictureStage.Moment
    private let coordinator: MetricsCoordinator
    @StateObject private var feed: FanNowFeed

    static let title = "Who makes the heat"

    init(moment: PictureStage.Moment, coordinator: MetricsCoordinator) {
        self.moment = moment
        self.coordinator = coordinator
        _feed = StateObject(wrappedValue: FanNowFeed(coordinator: coordinator))
    }

    var body: some View {
        let colors = Cutaway.colors(for: FanPanelCards.destination)
        VStack(spacing: Cutaway.Space.cardGap) {
            FanCards(fans: feed.fans, isPaused: moment == .paused)
            PanelCard(
                destination: FanPanelCards.destination, title: Self.title, note: moment == .paused ? "Last processor power" : "Processor power now"
            ) {
                if let makers = feed.makers {
                    ScaleBar(
                        destination: FanPanelCards.destination, parts: makers.rows.map { .init(name: $0.name, value: $0.watts, ink: $0.ink) },
                        format: { AppText.value($0, of: .processorPower) })
                        .padding(.bottom, 3)
                        // The rows say the same.
                        .accessibilityHidden(true)
                    if makers.isIdle {
                        text("macOS reports no processor power for any app.", colors)
                    } else {
                        VStack(spacing: 0) {
                            // As on the board: the bar above shows everything else.
                            ForEach(makers.rows.filter { !$0.isEverythingElse }) { HeatMakerRow(row: $0).equatable() }
                        }
                    }
                } else {
                    text(moment == .paused ? "Paused before the apps were read." : "Reading the apps…", colors)
                }
            }
        }
        .background(WindowSight { feed.setSeen($0) })
        .onAppear {
            coordinator.startProcessDemand()
            AppIconCache.shared.startDemand()
        }
        .onDisappear {
            AppIconCache.shared.stopDemand()
            coordinator.stopProcessDemand()
        }
    }

    private func text(_ text: String, _ colors: Cutaway.Colors) -> some View {
        Text(text).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard).frame(minHeight: 30)
    }
}

private struct HeatMakerRow: View, Equatable {
    let row: HeatMakers.Row
    @Environment(\.openApp) private var openApp
    @Environment(\.isChartPaused) private var isPaused
    @State private var isPointedAt = false

    nonisolated static func == (a: Self, b: Self) -> Bool { a.row == b.row }

    var body: some View {
        let colors = Cutaway.colors(for: FanPanelCards.destination)
        ChartRow(id: row.id, select: row.isEverythingElse ? nil : { openApp($0) }) {
            HStack(spacing: 9) {
                ChartInkDot(ink: row.ink, destination: FanPanelCards.destination)
                Group {
                    if row.isEverythingElse { AppIcon(.everythingElse, side: 20) } else { AppIcon(path: row.path, isSystem: row.isSystem, side: 20) }
                }
                .saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(row.name).cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(colors.text).truncationMode(.tail)
                    if let note = row.note {
                        Text(note).cutaway(Cutaway.Typography.smallNumber).foregroundStyle(colors.secondTextOnCard).layoutPriority(1)
                    }
                }
                Spacer(minLength: 8)
                Text(row.text).cutaway(Cutaway.Typography.rowValue).foregroundStyle(colors.text).layoutPriority(2)
            }
            .lineLimit(1)
            .frame(height: 30)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .circular).fill(isPointedAt ? colors.track : .clear).padding(.horizontal, -6)
            }
        }
        .onHover { isPointedAt = $0 && !row.isEverythingElse }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([row.name, row.note, row.text].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(row.isEverythingElse ? [] : .isButton)
        .accessibilityAction { if !row.isEverythingElse { openApp(row.id) } }
        .accessibilityHint(row.isEverythingElse ? "" : "Shows details")
    }
}

/// How fast each fan was, what it can do, and what that sounds like (`part3.js`, Details).
struct FanDetails: View {
    @StateObject private var feed: FanDetailsFeed
    private static let destination = FanPanelCards.destination
    static let title = "Last 15 minutes"

    static let explanation = "The line is how your fans usually answer the heat. The bright part was measured on this Mac while iStats runs; the "
        + "dashed part is an estimate. The heat is that of the hottest sensor, averaged over the last minute, because fans do not answer short "
        + "peaks. Temperature shows the heat of this moment. macOS sets the speed; iStats only reads it."

    init(coordinator: MetricsCoordinator) {
        _feed = StateObject(wrappedValue: FanDetailsFeed(coordinator: coordinator))
    }

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if let reading = feed.reading {
                speeds(reading)
                PanelCard(destination: Self.destination, title: reading.fans.count == 1 ? "What the fan can do" : "What each fan can do") {
                    VStack(spacing: 0) {
                        ForEach(reading.fans) { fan in
                            row("\(fan.name), slowest to fastest", fan.range)
                        }
                    }
                }
                PanelCard(destination: Self.destination, title: "What you hear") {
                    VStack(spacing: 0) { ForEach(reading.zones, id: \.name) { row($0.name, $0.value) } }
                }
                PanelCard(destination: Self.destination, title: "Reading the chart") {
                    Text(Self.explanation).cutaway(Cutaway.Typography.body).boardLines()
                        .foregroundStyle(Cutaway.colors(for: Self.destination).secondTextOnCard).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    private func row(_ name: String, _ value: String) -> some View {
        ReadingRow(destination: Self.destination, name: name, value: value).accessibilityElement(children: .combine)
    }

    private func speeds(_ reading: FanDetailsReading) -> some View {
        let colors = Cutaway.colors(for: Self.destination)
        return PanelCard(destination: Self.destination, title: Self.title, term: .fanRpmRange) {
            VStack(spacing: 0) {
                ForEach(reading.fans) { fan in
                    HStack(spacing: 12) {
                        Text(fan.name).cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard)
                            .frame(width: 62, alignment: .leading)
                        MinuteArea(
                            destination: Self.destination, size: CGSize(width: 200, height: 30), points: fan.points, longestGap: HistorySeries.longestGap,
                            style: .line, maximum: reading.top, end: reading.end, seconds: FanSpeedLog.seconds)
                        Spacer(minLength: 0)
                        Text(fan.speed).cutaway(Cutaway.Typography.appValue).foregroundStyle(colors.text).fixedSize()
                    }
                    .lineLimit(1)
                    .frame(height: 38)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(fan.name), \(fan.speed)")
                }
                if let fastest = reading.fastest { row(fastest.name, fastest.value) }
            }
        }
    }
}

/// What macOS does without fans, and the way to the panel that shows more (`A-Fans-None`).
struct InsteadOfFans: View {
    @StateObject private var feed: TemperatureFeed
    private static let destination = FanPanelCards.destination

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        _feed = StateObject(wrappedValue: TemperatureFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        let colors = Cutaway.colors(for: Self.destination), shown = feed.shown
        PanelCard(destination: Self.destination, title: "Instead of fans") {
            Text("When this Mac gets hot, macOS slows the processor a little until it cools down.")
                .cutaway(Cutaway.Typography.body).boardLines().foregroundStyle(colors.secondTextOnCard)
                .fixedSize(horizontal: false, vertical: true).padding(.bottom, 2)
            VStack(spacing: 0) {
                ReadingRow(destination: Self.destination, name: "Hottest now", value: Self.hottest(shown)).accessibilityElement(children: .combine)
                ReadingRow(
                    destination: Self.destination, name: "Thermal pressure", term: .thermalState, value: shown.pressure?.displayName ?? "Not reported")
            }
            Button { PanelController.shared.swap(to: .category(.thermal), from: Self.destination) } label: {
                Text("Open Temperature").cutaway(Cutaway.Typography.bodyStrong).foregroundStyle(colors.buttonText)
                    .frame(maxWidth: .infinity).frame(height: 36)
                    .background(Capsule(style: .circular).fill(colors.button))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 5)
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    /// The part that the picture names, or the sensor if it belongs to none.
    static func hottest(_ shown: TemperatureFeed.Shown) -> String {
        guard let reading = shown.reading, let peak = reading.peak else { return "Not reported" }
        let source = reading.shown(nil, on: shown.mac), part = reading.part(source) ?? peak
        return "\(source?.displayName ?? part.sensor), \(TemperatureReading.degrees(part.celsius, shown.unit))"
    }
}
