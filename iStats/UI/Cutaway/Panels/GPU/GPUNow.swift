import SwiftUI
import iStatsCore

/// Who draws, and how much graphics memory is taken, as on the boards `A-GPU` and `A-GPU-Missing`.
struct GPUNow: View {
    let moment: PictureStage.Moment
    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    @StateObject private var feed: GPUNowFeed

    init(moment: PictureStage.Moment, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        self.moment = moment
        self.coordinator = coordinator
        self.preferences = preferences
        _feed = StateObject(wrappedValue: GPUNowFeed(coordinator: coordinator))
    }

    static let title = "Who is drawing"

    private static let destination = GPUCards.destination

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            if feed.chip?.hasLoad == false { missing } else { apps }
            if let chip = feed.chip, let memory = chip.memory { self.memory(memory, share: chip.share) }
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

    private var apps: some View {
        let colors = Cutaway.colors(for: Self.destination)
        return PanelCard(destination: Self.destination, title: Self.title, note: "Last minute") {
            if let minute = feed.minute {
                if !minute.rows.isEmpty {
                    VStack(spacing: 0) { ForEach(minute.rows) { GPUAppRow(row: $0, maximum: minute.maximum, end: minute.end) } }
                }
                if minute.rows.isEmpty || minute.isMostlyUnnamed {
                    Text(minute.isMostlyUnnamed
                        ? "macOS names no app for most of the work of the last minute."
                        : "No app has used the graphics chip in the last minute.")
                        .cutaway(Cutaway.Typography.body).foregroundStyle(colors.secondTextOnCard).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                WaitingShapes(destination: Self.destination)
                    .overlay(alignment: .top) {
                        Text(moment == .paused ? "Paused before the apps were read." : "Reading the apps…")
                            .cutaway(Cutaway.Typography.body).foregroundStyle(colors.text).frame(height: StackedMinute.size.height)
                    }
            }
        }
    }

    private var missing: some View {
        PanelCard(destination: Self.destination, title: Self.title) {
            Text("This list comes back with the reading. iStats keeps asking \(Self.often(preferences.refreshInterval)).")
                .cutaway(Cutaway.Typography.body).boardLines()
                .foregroundStyle(Cutaway.colors(for: Self.destination).secondTextOnCard).fixedSize(horizontal: false, vertical: true)
            MissingReadingButtons(
                destination: Self.destination, tryAgain: { coordinator.triggerImmediateSample(for: .gpu) }, copyDiagnostics: coordinator.copyDiagnostics)
                .padding(.top, 7)
        }
    }

    static func often(_ seconds: TimeInterval) -> String {
        seconds == 1 ? "every second" : seconds.rounded() == seconds ? "every \(Int(seconds)) seconds" : String(format: "every %.1f seconds", seconds)
    }

    private func memory(_ text: String, share: Double?) -> some View {
        PanelCard(destination: Self.destination, title: "Graphics memory", term: .vramWorkingSet, note: text) {
            if let share {
                ScaleBar(
                    destination: Self.destination,
                    parts: [.init(name: "Used", value: share, ink: .accent), .init(name: "Free", value: 1 - share, ink: nil)],
                    format: { "\(Int(($0 * 100).rounded()))%" })
                    // The note says the same.
                    .accessibilityHidden(true)
                    .padding(.top, 1)
            }
        }
    }
}

/// One app with its last minute. Opens the app card.
private struct GPUAppRow: View {
    let row: GPUMinute.Row
    let maximum: Double
    let end: TimeInterval

    @Environment(\.openApp) private var openApp
    @Environment(\.isChartPaused) private var isPaused
    @State private var isPointedAt = false

    var body: some View {
        let colors = Cutaway.colors(for: GPUCards.destination)
        Button { openApp(row.id) } label: {
            HStack(spacing: 9) {
                AppIcon(path: row.path, isSystem: row.isSystem, side: 26).saturation(isPaused ? CutawayPalette.pausedCardSaturation : 1)
                Text(row.name).cutaway(Cutaway.Typography.bodyMedium).foregroundStyle(colors.text).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MinuteArea(
                    destination: GPUCards.destination, size: CGSize(width: 150, height: 34), points: row.points, longestGap: GPUMinute.longestGap,
                    style: .strip, maximum: maximum, end: end)
                Text(row.text).cutaway(Cutaway.Typography.rowValue).foregroundStyle(colors.text).fixedSize()
                    .frame(width: 40, alignment: .trailing)
            }
            .lineLimit(1)
            .frame(height: 60)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .circular).fill(isPointedAt ? colors.track : .clear).padding(.horizontal, -6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isPointedAt = $0 }
        .help(row.name)
        .accessibilityLabel("\(row.name), \(row.text) of the GPU")
        .accessibilityHint("Shows details")
    }
}
