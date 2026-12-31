import AppKit
import Combine
import SwiftUI
import UserNotifications
import iStatsCore

/// Whether macOS shows banners of iStats, and what the pages ask of it. Tests pass their own, so that they never ask macOS for
/// permission and never send a banner.
@MainActor
final class AlertBanners: ObservableObject {
    enum Permission { case allowed, notAsked, blocked }

    @Published var permission: Permission
    /// Looks again: it may have changed in System Settings.
    var refresh: @MainActor () async -> Void = {}
    /// Lets macOS ask the user.
    var ask: () -> Void = {}
    /// The same, but only if macOS has not asked yet.
    var askIfNeeded: () -> Void = {}
    var sendTest: @MainActor () async -> Void = {}
    /// Opens the panel that explains an alert, as a click on its banner does.
    var showPanel: (AlertKind) -> Void = { _ in }

    init(_ permission: Permission) { self.permission = permission }

    static let live: AlertBanners = {
        let manager = NotificationManager.shared, banners = AlertBanners(permission(manager.authorizationStatus))
        banners.refresh = { await manager.refreshAuthorizationStatus() }
        banners.ask = { Task { await manager.requestAuthorization() } }
        banners.askIfNeeded = { manager.requestAuthorizationIfNeeded() }
        banners.sendTest = {
            // The first test is a good moment for macOS to ask.
            if manager.authorizationStatus == .notDetermined { await manager.requestAuthorization() }
            if manager.isAuthorized { await AlertCoordinator.shared.sendTestNotification() }
        }
        banners.showPanel = { manager.onNotificationClicked?(AlertCoordinator.AlertType(kind: $0).notificationIdentifier) }
        banners.following = manager.$authorizationStatus.dropFirst().sink { [weak banners] in banners?.permission = permission($0) }
        return banners
    }()
    private var following: AnyCancellable?

    static func permission(_ status: UNAuthorizationStatus) -> Permission {
        switch status {
        case .notDetermined: return .notAsked
        case .denied: return .blocked
        default: return .allowed
        }
    }
}

/// When to speak up: every alert as a sentence, tried against what already happened.
struct AlertsPage: View {
    @ObservedObject var store: PreferencesStore
    let coordinator: MetricsCoordinator
    let state: SettingsFeed.State
    @ObservedObject var navigation: SettingsNavigationModel
    let actions: SettingsActions
    @ObservedObject var banners: AlertBanners
    @StateObject private var sight = PreviewSight()

    static let notificationsURL = URL(string: "x-apple.systempreferences:com.apple.preference.notifications")!

    static func kinds(hasBattery: Bool) -> [AlertKind] {
        // In the order of the board, which is that of the sidebar.
        [.cpu, .memory, .temperature, .disk, .batteryLow, .batteryFull].filter { hasBattery || $0.category != .power }
    }

    var body: some View {
        SettingsPage(navigation: navigation) {
            PageTitle("When to speak up")
            if banners.permission != .allowed { permission.padding(.top, 16) }
            general.padding(.top, banners.permission == .allowed ? 16 : 10)
            ForEach(Self.kinds(hasBattery: state.hasBattery)) { kind in
                AlertSentence(
                    kind: kind, store: store, coordinator: coordinator, sight: sight, hasBattery: state.hasBattery, banners: banners,
                    options: [.alert(kind)] + (kind == .memory ? [.criticalMemoryOnly] : []))
                    .padding(.top, 10)
            }
            Lately(coordinator: coordinator, sight: sight, hasBattery: state.hasBattery, banners: banners)
        }
        .background(WindowSight { sight.isSeen.send($0) })
        .task { await banners.refresh() }
    }

    // MARK: - Banners

    private var permission: some View {
        let isBlocked = banners.permission == .blocked, text = Cutaway.color(light: CutawayPalette.bannerText(dark: false), dark: CutawayPalette.bannerText(dark: true))
        return HStack(spacing: 14) {
            Text(isBlocked ? "macOS blocks banners from iStats, so alerts only show in the panel."
                : "macOS has not allowed banners yet, so alerts only show in the panel.")
                .cutaway(Cutaway.Typography.groupTitle).lineSpacing(3).foregroundStyle(text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isBlocked {
                SettingsButton("Open System Settings", spoken: "Allow banners in System Settings", look: .onBanner) { actions.open(Self.notificationsURL) }
            } else {
                SettingsButton("Allow banners", look: .onBanner) { banners.ask() }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 22, bottom: 12, trailing: 12))
        .background(BannerGround())
        .accessibilityElement(children: .contain)
    }

    private struct BannerGround: View {
        @Environment(\.colorScheme) private var colorScheme

        var body: some View {
            let isDark = colorScheme == .dark, radius = Cutaway.Radius.banner
            SlantedFill(colors: CutawayPalette.bannerCard(dark: isDark), degrees: 95, radius: radius)
                .overlay(RoundedRectangle(cornerRadius: radius, style: .circular).strokeBorder(Color(CutawayPalette.bannerRing(dark: isDark)), lineWidth: 1))
        }
    }

    // MARK: - All alerts

    private var general: some View {
        SettingsCard {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    SentenceFlow {
                        SentenceText("Show alerts, and repeat one after", isSpoken: false)
                        PillMenu("Repeat an alert after", selection: Self.sharedRepeat(store), options: Self.repeats(store))
                    }
                    HStack(spacing: 12) {
                        SettingsButton("Send a test", spoken: "Send a test alert") { Task { await banners.sendTest() } }
                            .disabled(banners.permission == .blocked)
                        SettingsNote(Self.note(isOn: store.notificationsEnabled, isPaused: store.isSamplingPaused))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PillToggle("Show alerts", isOn: Self.showAlerts(store, banners))
            }
            .padding(.vertical, 12)
            .background { OptionLight(options: [.showAlerts, .alertRepeat, .testAlert]) }
            .padding(.top, 1)
            .accessibilityElement(children: .contain)
        }
    }

    static func note(isOn: Bool, isPaused: Bool) -> String {
        if !isOn { return "Alerts are off. Nothing below speaks up until you turn them on." }
        return isPaused ? "Everything is paused, so nothing speaks up now." : "The panel shows a problem for as long as it lasts."
    }

    static func showAlerts(_ store: PreferencesStore, _ banners: AlertBanners) -> Binding<Bool> {
        Binding(get: { store.notificationsEnabled }, set: {
            store.notificationsEnabled = $0
            if $0 { banners.askIfNeeded() }
        })
    }

    /// Nil while the alerts have different ones.
    static func sharedRepeat(_ store: PreferencesStore) -> Binding<TimeInterval?> {
        Binding(get: {
            let all = Set(store.alertRules.map(\.cooldownSeconds))
            return all.count == 1 ? all.first : nil
        }, set: { if let new = $0 { store.defaultAlertCooldownSeconds = new } })
    }

    static func repeats(_ store: PreferencesStore) -> [PillMenu<TimeInterval?>.Option] {
        let shared = sharedRepeat(store).wrappedValue
        let usual = AlertWords.repeats(with: shared ?? AlertRule.defaultCooldownSeconds).map { PillMenu<TimeInterval?>.Option($0.value, $0.title) }
        return shared == nil ? [.init(nil, "different times")] + usual : usual
    }
}

// MARK: - Lately

/// The latest alerts since iStats opened, newest first. Each opens the panel that explains it.
private struct Lately: View {
    let hasBattery: Bool
    let banners: AlertBanners
    private let clear: () -> Void
    @StateObject private var feed: Feed

    static let limit = 8

    init(coordinator: MetricsCoordinator, sight: PreviewSight, hasBattery: Bool, banners: AlertBanners) {
        self.hasBattery = hasBattery
        self.banners = banners
        clear = { coordinator.clearEndedAlerts() }
        _feed = StateObject(wrappedValue: Feed(coordinator, sight))
    }

    @MainActor
    final class Feed: ObservableObject {
        @Published private(set) var log: AlertLog
        private let watch: PanelWatch
        private var sight: AnyCancellable?

        init(_ coordinator: MetricsCoordinator, _ sight: PreviewSight) {
            log = coordinator.alertLog
            watch = PanelWatch([coordinator.$alertLog.dropFirst().map { _ in }.eraseToAnyPublisher()])
            watch.update = { [weak self] in if let self, coordinator.alertLog != self.log { self.log = coordinator.alertLog } }
            self.sight = sight.isSeen.sink { [weak self] in self?.watch.setSeen($0) }
        }
    }

    var body: some View {
        GroupTitle("Lately", remark: "Kept until iStats quits").background { OptionLight(options: [.recentAlerts]) }
        SettingsCard {
            if feed.log.records.isEmpty {
                SettingsNote("Nothing yet. An alert that spoke up is listed here.").padding(.vertical, 14)
            }
            ForEach(feed.log.records.prefix(Self.limit)) { record in
                Row(record: record, icon: SettingsMapContent.icon(record.kind.category, hasBattery)) { banners.showPanel(record.kind) }
            }
        }
        if !feed.log.records.isEmpty {
            SettingsButton("Clear finished", spoken: "Clear finished alerts", action: clear)
                .disabled(feed.log.ended.isEmpty)
                .padding(EdgeInsets(top: 12, leading: 0, bottom: 8, trailing: 0))
        }
    }

    private struct Row: View {
        let record: AlertRecord
        let icon: PartIcon
        let open: () -> Void
        @State private var isHovered = false

        var body: some View {
            let time = AlertsPage.time(of: record.since, now: Date()), length = record.lengthText.map { "Lasted \($0)" } ?? "Over"
            let panel = record.kind.category.displayName(hasBattery: true)
            Button(action: open) {
                HStack(spacing: 14) {
                    icon.view(.happened)
                        .foregroundStyle(Color(PaletteContrast.white))
                        .frame(width: Cutaway.SettingsSize.happenedTile, height: Cutaway.SettingsSize.happenedTile)
                        .background(RoundedRectangle(cornerRadius: Cutaway.Radius.happenedTile, style: .circular).fill(Cutaway.color(
                            light: CutawayPalette.widgetFill(record.kind.category, dark: false), dark: CutawayPalette.widgetFill(record.kind.category, dark: true))))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.condition).cutaway(Cutaway.Typography.happened).foregroundStyle(settingsColors.text).underline(isHovered)
                        if record.isActive { GoingOn(isGood: record.kind.severity.isQuiet) } else { Text(length).cutaway(Cutaway.Typography.body) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(time).cutaway(Cutaway.Typography.body).monospacedDigit()
                }
                .foregroundStyle(settingsColors.secondTextOnCard)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help("\(record.detail) Click to open the \(panel) panel.")
            .accessibilityLabel("\(record.condition), \(record.isActive ? "still going on" : length.lowercased()), \(time)")
            .accessibilityHint("Opens the \(panel) panel")
            .padding(.top, 1)
            .overlay(alignment: .top) { settingsColors.hairline.frame(height: 1) }
        }
    }
}

extension AlertsPage {
    /// "14:07", "Yesterday, 14:07" or "Mon, 14:07".
    static func time(of date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Yesterday, \(time)" }
        return "\(date.formatted(.dateTime.weekday(.abbreviated))), \(time)"
    }
}
