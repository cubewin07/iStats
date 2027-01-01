import SwiftUI
import iStatsCore

/// The Disk picture on real readings, in the place the frame gives it.
struct DrivePanelPicture: View {
    let stage: PictureStage
    private let coordinator: MetricsCoordinator
    @StateObject private var feed: DriveFeed

    init(stage: PictureStage, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.stage = stage
        self.coordinator = coordinator
        _feed = StateObject(wrappedValue: DriveFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        DrivePicture(reading: feed.reading, stage: stage)
            .background(WindowSight { feed.setSeen($0) })
            // Asked for only while the panel is open: finding out what macOS can clear is slow (ADR 0019).
            .onAppear { coordinator.startPurgeableDemand() }
            .onDisappear { coordinator.stopPurgeableDemand() }
    }
}

/// The cards of the Disk panel on its own three tabs, Now, Volumes and Health. Apps and History are the same in every panel.
struct DiskCards: View {
    static let destination = PanelDestination.category(.disk)

    let tab: PopoverTab
    let moment: PictureStage.Moment
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    var body: some View {
        Group {
            switch tab {
            case .detail: DriveCards(coordinator: coordinator, preferences: preferences)
            case .health: DriveHealthCards(coordinator: coordinator, preferences: preferences)
            default: DiskNow(moment: moment, coordinator: coordinator, preferences: preferences)
            }
        }
        .environment(\.isChartPaused, moment == .paused)
    }
}

/// Who reads and writes, and what macOS can clear (`A-Disk`).
struct DiskNow: View {
    private static let destination = DiskCards.destination
    private static let names = PairedBars.Names(first: "Read", second: "Write")

    let moment: PictureStage.Moment
    private let coordinator: MetricsCoordinator
    @StateObject private var feed: DiskNowFeed
    @Environment(\.openApp) private var openApp

    static func title(_ standard: Units.ByteUnitStandard) -> String { "Who is using it, in \(standard == .si ? "MB/s" : "MiB/s")" }

    init(moment: PictureStage.Moment, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.moment = moment
        self.coordinator = coordinator
        _feed = StateObject(wrappedValue: DiskNowFeed(coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        let standard = feed.standard
        VStack(spacing: Cutaway.Space.cardGap) {
            PanelCard(
                destination: Self.destination, title: Self.title(standard),
                trailing: AnyView(PairedBars.Legend(destination: Self.destination, names: Self.names))
            ) {
                if let users = feed.users, !users.rows.isEmpty {
                    PairedBars(
                        destination: Self.destination, names: .init(first: "Reading", second: "Writing"),
                        rows: users.rows.map {
                            .init(id: $0.id, name: $0.name, app: .init(path: $0.path, isSystem: $0.isMacOS || $0.path == nil), first: $0.read, second: $0.write)
                        },
                        format: { DiskUsers.text($0, standard) }, spoken: { "\(AppText.value($0, of: .disk, standard: standard))" },
                        select: { openApp($0) })
                        .padding(.top, 4)
                } else {
                    Text(feed.users != nil ? "No app reads or writes right now." : moment == .paused ? "Paused before the apps were read." : "Reading the apps…")
                        .cutaway(Cutaway.Typography.body).foregroundStyle(Cutaway.colors(for: Self.destination).secondTextOnCard).frame(minHeight: 30)
                }
            }
            PanelCard(destination: Self.destination) {
                ReadingRow(destination: Self.destination, name: "Purgeable, macOS can clear it", term: .diskSpace, value: feed.purgeable)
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
}

/// Every drive that Finder shows, with its space (`part3.js`, Volumes).
struct DriveCards: View {
    private static let destination = DiskCards.destination
    @StateObject private var feed: DiskCardFeed<[DriveCard]>
    @StateObject private var ejector: DriveEjector

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore, ejector: DriveEjector? = nil) {
        _feed = StateObject(wrappedValue: DiskCardFeed(coordinator: coordinator, preferences: preferences) {
            DriveCard.cards($0, fullPercent: preferences.alertRule(for: .disk).threshold)
        })
        _ejector = StateObject(wrappedValue: ejector ?? DriveEjector())
    }

    var body: some View {
        let drives = feed.reading ?? [], colors = Cutaway.colors(for: Self.destination)
        LazyVStack(spacing: Cutaway.Space.cardGap) {
            if drives.isEmpty {
                PanelCard(destination: Self.destination) {
                    Text("macOS does not report any drive right now.").cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard)
                }
            }
            ForEach(drives) { DriveCardView(drive: $0, result: ejector.results[$0.id], eject: ejector.eject) }
            ForEach(ejector.farewells(without: drives), id: \.self) {
                Text($0).cutaway(Cutaway.Typography.body).foregroundStyle(colors.text).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
            }
        }
        .onChange(of: drives.map(\.id)) { [before = drives.map(\.id)] now in ejector.forget(now.filter { !before.contains($0) }) }
        .background(WindowSight { feed.setSeen($0) })
    }
}

private struct DriveCardView: View {
    let drive: DriveCard
    let result: DriveEjector.Result?
    let eject: (DriveCard) -> Void
    @Environment(\.isChartPaused) private var isPaused

    var body: some View {
        let destination = DiskCards.destination, colors = Cutaway.colors(for: destination)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(drive.name).cutaway(Cutaway.Typography.driveName).foregroundStyle(colors.text).truncationMode(.middle)
                    Text(drive.isStartup ? "Startup disk" : drive.canEject ? "External" : "Mounted drive").cutaway(Cutaway.Typography.small)
                        .foregroundStyle(colors.secondTextOnCard).fixedSize()
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                button(.folder, "Show \(drive.name) in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: drive.id)])
                }
                if drive.canEject {
                    button(.eject, "Eject \(drive.name)") { eject(drive) }.disabled(isBusy).steppedBack(isBusy, to: 0.4)
                }
            }
            .frame(height: 28)
            ScaleBar(
                destination: destination,
                parts: [
                    .init(name: "Used", value: drive.used, ink: drive.isNearlyFull ? .nearlyFull : .accent),
                    .init(name: "Free", value: 1 - drive.used, ink: nil),
                ],
                format: { "\(Int(($0 * 100).rounded()))%" })
                .padding(EdgeInsets(top: 8, leading: 0, bottom: 10, trailing: 0))
                // The sentence says the same.
                .accessibilityHidden(true)
            Text(drive.sentence).cutaway(Cutaway.Typography.small).boardLines(2).foregroundStyle(colors.secondTextOnCard)
            if let words {
                Text(words).cutaway(Cutaway.Typography.small).foregroundStyle(colors.text).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
        }
        .padding(EdgeInsets(top: 11, leading: 14, bottom: 12, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardGround(destination: destination, radius: Cutaway.Radius.card))
        .accessibilityElement(children: .contain)
    }

    private var isBusy: Bool { if case .busy = result { return true } else { return false } }

    private var words: String? {
        switch result {
        case .busy(let name): return "Ejecting \(name)…"
        case .failed(let text), .done(let text): return text
        case nil: return nil
        }
    }

    private func button(_ icon: PartIcon, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon.view(.header).foregroundStyle(Cutaway.colors(for: DiskCards.destination).text)
                .frame(width: Cutaway.Size.headerButton, height: Cutaway.Size.headerButton).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}

/// How worn the SSD is, and how often it is asked (`part3.js`, Health).
struct DriveHealthCards: View {
    static let title = "SSD health"
    private static let destination = DiskCards.destination
    @StateObject private var feed: DiskCardFeed<DriveHealthReading>

    init(coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        _feed = StateObject(wrappedValue: DiskCardFeed(coordinator: coordinator, preferences: preferences) {
            DriveHealthReading($0, unit: preferences.temperatureUnit)
        })
    }

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if let reading = feed.reading {
                PanelCard(destination: Self.destination, title: Self.title, term: .ssdWear) {
                    if reading.health.isEmpty {
                        Text("This drive does not report its health.").cutaway(Cutaway.Typography.body)
                            .foregroundStyle(Cutaway.colors(for: Self.destination).secondTextOnCard)
                    }
                    rows(reading.health)
                }
                PanelCard(destination: Self.destination, title: "Activity", term: .iops) { rows(reading.activity) }
            }
        }
        .background(WindowSight { feed.setSeen($0) })
    }

    private func rows(_ rows: [DriveHealthReading.Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.name) {
                ReadingRow(destination: Self.destination, name: $0.name, value: $0.value).accessibilityElement(children: .combine)
            }
        }
    }
}
