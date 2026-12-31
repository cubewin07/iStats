import SwiftUI
import iStatsCore

/// The Network picture on real readings, in the place the frame gives it.
struct NetworkPanelPicture: View {
    let stage: PictureStage
    @StateObject private var feed: NetworkFeed
    /// Kept, not watched: only the pointer of the picture and its numbers follow it.
    @State private var pointer = ChartScrub()

    init(stage: PictureStage, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.stage = stage
        _feed = StateObject(wrappedValue: NetworkFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        NetworkPicture(reading: feed.reading, stage: stage, pointer: pointer)
            .background(WindowSight { feed.setSeen($0) })
    }
}

/// The cards of the Network panel on its own two tabs, Now and Connection. History is the same in every panel.
struct NetworkCards: View {
    static let destination = PanelDestination.category(.network)

    let tab: PopoverTab
    let moment: PictureStage.Moment
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        Group {
            if tab == .detail {
                NetworkConnectionCards(coordinator: coordinator, preferences: preferences)
            } else {
                NetworkNow(coordinator: coordinator, preferences: preferences)
            }
        }
        .environment(\.isChartPaused, moment == .paused)
    }
}

/// How fast the internet answers, what that is good for, and how much went through (`A-Network`).
struct NetworkNow: View {
    static let title = "Response time"
    private static let destination = NetworkCards.destination

    @StateObject private var feed: NetworkCardFeed<NetworkNowReading>
    @State private var scrub: ChartScrub

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore, scrub: ChartScrub = ChartScrub()) {
        _scrub = State(initialValue: scrub)
        _feed = StateObject(wrappedValue: NetworkCardFeed(coordinator: coordinator, preferences: preferences) {
            NetworkNowReading(
                $0, responses: coordinator.responses, fastestDownload: coordinator.fastestDownload.bytesPerSecond, since: coordinator.networkTotalsSince,
                interface: preferences.networkInterfaceSelection, unit: preferences.networkUnit, standard: preferences.byteUnitStandard,
                isPaused: coordinator.isSamplingPaused)
        })
    }

    var body: some View {
        let colors = Cutaway.colors(for: Self.destination)
        VStack(spacing: Cutaway.Space.cardGap) {
            if let reading = feed.reading {
                PanelCard(destination: Self.destination, title: Self.title, term: .latency, trailing: AnyView(delay(reading))) {
                    MinuteArea(
                        destination: Self.destination, size: CGSize(width: 368, height: 44), points: reading.response.points,
                        longestGap: ResponseLog.longestGap, style: .wide, maximum: Self.top(reading.response), end: reading.response.now,
                        seconds: ResponseLog.seconds, span: "5 minutes", marks: reading.response.slowMoments.map(\.timestamp), name: Self.title,
                        format: NetworkNowReading.milliseconds, scrub: scrub)
                        .background(alignment: .bottom) {
                            // Without an answer there is still a place for one.
                            if reading.response.points.isEmpty { Capsule().fill(colors.track).frame(height: 2) }
                        }
                    Text(reading.sentence).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
                }
                PanelCard(destination: Self.destination, title: "Good enough for") {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(reading.uses, id: \.name) { use($0, colors).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    .padding(.top, 2)
                }
                PanelCard(destination: Self.destination) {
                    VStack(spacing: 0) {
                        ReadingRow(destination: Self.destination, name: reading.totals.name, value: reading.totals.value)
                            .accessibilityElement(children: .combine)
                        DetailRow(destination: Self.destination, name: "Local IPv4", value: reading.address ?? "None", copies: reading.address)
                    }
                }
            }
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    /// The board's scale ends at 100 ms, so that a fast connection looks calm. Slower answers make room for themselves.
    static func top(_ response: ResponseReading) -> Double { max(100, (response.points.map(\.value).max() ?? 0) * 1.1) }

    private func delay(_ reading: NetworkNowReading) -> some View {
        let points = reading.response.points, now = reading.delay
        return ChartNumbers(
            destination: Self.destination, spacing: 0,
            parts: { moment in
                var text = now
                if let moment, let point = HistorySeries.near(moment, in: points).min(by: { abs($0.timestamp - moment) < abs($1.timestamp - moment) }),
                   abs(point.timestamp - moment) <= ResponseLog.longestGap / 2 {
                    text = "\(NetworkNowReading.milliseconds(point.value)) at \(HeatDay.clock(Date(timeIntervalSince1970: point.timestamp)))"
                }
                return [.init(text: text, style: Cutaway.Typography.smallNumber, isQuiet: true)]
            }, scrub: scrub, isTrailing: true)
            .frame(width: 160, height: 18)
            // AppKit draws it, so VoiceOver needs its own words.
            .overlay { Color.clear.accessibilityElement().accessibilityLabel(now) }
    }

    private func use(_ use: NetworkNowReading.Use, _ colors: Cutaway.Colors) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Group {
                switch use.mark {
                case .good: PartIcon.check.view(size: 14, lineWidth: 2.4).foregroundStyle(colors.accent)
                case .notGood: PartIcon.cross.view(size: 14, lineWidth: 2.4).foregroundStyle(NetworkPicture.color(CutawayPalette.attention))
                case .open: Circle().strokeBorder(colors.secondTextOnCard, lineWidth: 1.4).frame(width: 10, height: 10).frame(width: 14, height: 14)
                }
            }
            .padding(.top, 2)
            VStack(alignment: .leading, spacing: 0) {
                Text(use.name).cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(colors.text).frame(height: 17)
                Text(use.words).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(use.name): \(use.mark == .good ? "good enough, " : use.mark == .notGood ? "not good enough, " : "")\(use.words)")
    }
}

/// The radio link, the way out, and every interface of this Mac (`part3.js`, Connection).
struct NetworkConnectionCards: View {
    static let title = "Wi-Fi signal"
    private static let destination = NetworkCards.destination
    @StateObject private var feed: NetworkCardFeed<NetworkConnectionReading>

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        _feed = StateObject(wrappedValue: NetworkCardFeed(coordinator: coordinator, preferences: preferences) {
            NetworkConnectionReading(
                $0.value, interface: preferences.networkInterfaceSelection, unit: preferences.networkUnit, standard: preferences.byteUnitStandard)
        })
    }

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if let reading = feed.reading {
                PanelCard(destination: Self.destination, title: Self.title) {
                    if let note = reading.signalNote {
                        Text(note).cutaway(Cutaway.Typography.body).foregroundStyle(Cutaway.colors(for: Self.destination).secondTextOnCard)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    rows(reading.signal)
                }
                PanelCard(destination: Self.destination, title: "Route") { rows(reading.route) }
                PanelCard(destination: Self.destination, title: "All interfaces", note: "\(reading.interfaces.count)") {
                    // A Mac can have thirty: only those in sight are made.
                    LazyVStack(spacing: 0) {
                        ForEach(reading.interfaces) {
                            ReadingRow(destination: Self.destination, name: $0.name, value: $0.value).accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    private func rows(_ rows: [NetworkConnectionReading.Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { DetailRow(destination: Self.destination, name: $0.name, value: $0.value, term: $0.term, copies: $0.copies) }
        }
    }
}
