import AppKit
import ServiceManagement
import SwiftUI
import iStatsCore

/// What the pages do outside the preferences. Tests pass their own, so that they never touch the real login item,
/// the Dock or another app.
@MainActor
struct SettingsActions {
    var setLaunchAtLogin: (Bool) -> Void
    var setDockIcon: (Bool) -> Void
    var open: (URL) -> Void
    var showInFinder: (URL) -> Void
    var copy: (String) -> Void
    var showWelcome: () -> Void

    static let live = SettingsActions(
        setLaunchAtLogin: { LaunchAtLoginManager.shared.setLaunchAtLogin(enabled: $0) },
        setDockIcon: { DockIconManager.shared.setDockIconVisible($0) },
        open: { NSWorkspace.shared.open($0) },
        showInFinder: { NSWorkspace.shared.activateFileViewerSelecting([$0]) },
        copy: {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString($0, forType: .string)
        },
        showWelcome: { NotificationCenter.default.post(name: SettingsSection.showWelcomeNotificationName, object: nil) })
}

/// Refresh, pause, startup, units and reset.
struct BasicsPage: View {
    @ObservedObject var store: PreferencesStore
    let state: SettingsFeed.State
    let navigation: SettingsNavigationModel
    let actions: SettingsActions
    @ObservedObject var launchManager: LaunchAtLoginManager = .shared

    @State private var isAskingToReset = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let loginItemsURL = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!
    static let accessibilityURL = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?Seeing_Display")!

    var body: some View {
        SettingsPage(navigation: navigation) {
            PageTitle("The basics")
            GroupTitle("How often", top: 18)
            SettingsCard {
                SentenceRow(note: refreshNote, options: [.refreshInterval]) {
                    SentenceText("Refresh every", isSpoken: false)
                    PillMenu("Refresh every", selection: $store.refreshInterval, options: Self.intervals(with: store.refreshInterval))
                        .disabled(store.isSamplingPaused)
                }
                SentenceRow("Pause in Low Power Mode", option: .pauseInLowPowerMode, isOn: $store.autoPauseOnLowPowerMode)
                SentenceRow("Pause everything now", option: .pauseMonitoring, isOn: $store.isSamplingPaused)
            }
            GroupTitle("Starting up")
            SettingsCard {
                SentenceRow("Open iStats when I log in", option: .launchAtLogin, isOn: Self.launchAtLogin(store, actions))
                if launchManager.status == .requiresApproval {
                    SentenceRow("macOS needs your approval", option: .launchAtLogin, button: "Approve in System Settings…") { actions.open(Self.loginItemsURL) }
                }
                SentenceRow("Show an icon in the Dock", option: .showDockIcon, isOn: Self.dockIcon(store, actions))
                SentenceRow("Check for updates by itself", option: .automaticUpdates, isOn: $store.automaticallyChecksForUpdates)
            }
            GroupTitle("Units")
            SettingsCard {
                SentenceRow(options: [.temperatureUnit, .networkUnit]) {
                    SentenceText("Heat in", isSpoken: false)
                    PillMenu("Temperature unit", selection: $store.temperatureUnit, options: [.init(.celsius, "°C"), .init(.fahrenheit, "°F")])
                    SentenceText("and network speed in", isSpoken: false)
                    PillMenu("Network speed unit", selection: $store.networkUnit, options: [.init(.bytesPerSecond, "MB/s"), .init(.bitsPerSecond, "Mbps")])
                }
                SentenceRow(options: [.storageUnit]) {
                    SentenceText("Storage in", isSpoken: false)
                    PillMenu("Storage unit", selection: $store.byteUnitStandard, options: [
                        .init(.si, "decimal, like Finder (1000)"), .init(.iec, "binary (1024)"),
                    ])
                }
            }
            GroupTitle("Motion")
            SettingsCard {
                SentenceRow(
                    "Motion and transparency follow macOS",
                    note: reduceMotion ? "Reduce Motion is on, so charts and fans do not animate." : nil,
                    option: .motion, button: "Accessibility settings…"
                ) { actions.open(Self.accessibilityURL) }
            }
            SettingsButton("Reset all settings…", look: .destructive) { isAskingToReset = true }
                .background { OptionLight(options: [.reset], radius: 22) }
                .padding(EdgeInsets(top: 18, leading: 0, bottom: 6, trailing: 0))
        }
        .onAppear { launchManager.refreshStatus() }
        // The user may be coming back from approving the login item in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in launchManager.refreshStatus() }
        .confirmationDialog("Reset all settings to their defaults?", isPresented: $isAskingToReset, titleVisibility: .visible) {
            Button("Reset Settings", role: .destructive) { Self.reset(store, actions) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This restores the default refresh interval and units, resets the menu bar items, and turns alerts off.")
        }
    }

    // MARK: - What the controls change

    /// The usual ones and the stored one, so that a value set elsewhere is never replaced silently.
    static func intervals(with stored: TimeInterval) -> [PillMenu<TimeInterval>.Option] {
        Set([0.5, 1, 2, 5, 10, 30, 60, stored]).sorted().map { interval in
            let number = interval == interval.rounded() ? String(Int(interval)) : String(format: "%.1f", interval)
            return .init(interval, interval == 1 ? "1 second" : "\(number) seconds")
        }
    }

    static func launchAtLogin(_ store: PreferencesStore, _ actions: SettingsActions) -> Binding<Bool> {
        Binding(get: { store.launchAtLogin }, set: {
            store.launchAtLogin = $0
            actions.setLaunchAtLogin($0)
        })
    }

    static func dockIcon(_ store: PreferencesStore, _ actions: SettingsActions) -> Binding<Bool> {
        Binding(get: { store.showDockIcon }, set: {
            store.showDockIcon = $0
            actions.setDockIcon($0)
        })
    }

    static func reset(_ store: PreferencesStore, _ actions: SettingsActions) {
        store.resetToDefaults()
        actions.setDockIcon(store.showDockIcon)
        actions.setLaunchAtLogin(store.launchAtLogin)
    }

    private var refreshNote: String {
        Self.refreshNote(
            isPaused: store.isSamplingPaused, isLowPower: state.isLowPower, pausesInLowPower: store.autoPauseOnLowPowerMode,
            hasBattery: state.hasBattery, hasFans: state.hasFans)
    }

    static func refreshNote(isPaused: Bool, isLowPower: Bool, pausesInLowPower: Bool, hasBattery: Bool, hasFans: Bool) -> String {
        if isPaused { return "Monitoring is paused. The menu bar shows one small icon until you resume." }
        // Low Power Mode paused monitoring when it turned on, so running now means the user resumed it.
        if isLowPower && pausesInLowPower {
            return "You resumed monitoring in Low Power Mode. It pauses again the next time Low Power Mode turns on."
        }
        let names = ["heat", hasFans ? "fans" : nil, hasBattery ? "battery" : nil].compactMap { $0 }
        let list = names.count == 3 ? "\(names[0]), \(names[1]) and \(names[2])" : names.joined(separator: " and ")
        return "Faster uses more energy. With panels closed, \(list) \(names.count == 1 ? "refreshes" : "refresh") every 6 seconds or slower."
    }
}
