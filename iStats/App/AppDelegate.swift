import AppKit
import iStatsCore

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public private(set) var menuBarController: MenuBarController?

    public func applicationWillFinishLaunching(_ notification: Notification) {
        if Cutaway.isEnabled {
            Cutaway.drawLettersAsOnTheBoards()
            PreferencesStore.useUnitsOfTheBoards()
        }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        if Self.isRealLaunch { quitOlderCopies() }

        // Enforce activation policy according to settings (default: .accessory via LSUIElement).
        DockIconManager.shared.applyCurrentPolicy()

        if Self.isRealLaunch {
            LaunchAtLoginManager.shared.reconcileAtLaunch(store: .shared)
        }

        // Register system notifications delegate and sync status
        NotificationManager.shared.register()

        // Evaluate macOS Low Power Mode before starting background metrics collection
        MetricsCoordinator.shared.evaluateLowPowerModeState()

        // Start background metrics collection
        MetricsCoordinator.shared.start()

        // Start metric alert threshold monitor
        AlertCoordinator.shared.start()

        // Ensure the single Settings window controller observes deep-link notifications from launch.
        _ = PreferencesWindowController.shared

        // Ensure the Welcome window observes "Show Welcome Again" notifications from launch,
        // and present it automatically only when onboarding has not been completed yet.
        _ = WelcomeWindow.shared
        if NSClassFromString("XCTestCase") == nil {
            WelcomeWindow.shared.showIfNeeded()
        }

        // Install the menu bar item and detail popover.
        menuBarController = MenuBarController()
        if NSClassFromString("XCTestCase") == nil {
            menuBarController?.startTrackingManualReorder()
            UpdateManager.shared.pruneStaleStagingDirectories()
            NotificationManager.shared.onNotificationClicked = { [weak self] in self?.openNotification($0) }
            UpdateManager.shared.onUpdateFound = { [weak self] in self?.announce($0) }
            UpdateManager.shared.startAutomaticChecks()
        }
        if Self.isRealLaunch { suggestMovingToApplicationsIfNeeded() }
    }

    /// False in tests and in debug runs on scratch settings, which must not touch the user's own copy.
    private static var isRealLaunch: Bool {
        #if DEBUG
        if PreferencesStore.shouldUseScratchDefaults() { return false }
        #endif
        return NSClassFromString("XCTestCase") == nil
    }

    // MARK: - Other Copies

    /// Two copies, such as an old one in Downloads and a new one in Applications, would fill the menu bar twice.
    private func quitOlderCopies() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        let me = NSRunningApplication.current
        let older = AppInstance.superseded(
            by: AppInstance(pid: me.processIdentifier, launchDate: me.launchDate),
            among: running.map { AppInstance(pid: $0.processIdentifier, launchDate: $0.launchDate) }
        ).map(\.pid)
        for app in running where older.contains(app.processIdentifier) {
            app.terminate()
        }
    }

    // MARK: - Install Location

    private func suggestMovingToApplicationsIfNeeded() {
        let location = InstallLocation.classify(bundlePath: Bundle.main.bundlePath, homeDirectory: NSHomeDirectory())
        guard location.needsMove, !PreferencesStore.shared.hidesMoveToApplicationsHint else { return }
        // Let the menu bar and the Welcome window appear first.
        Task { @MainActor in
            let alert = NSAlert()
            alert.messageText = "Move iStats to your Applications folder"
            alert.informativeText = "Updates and Open at Login need iStats to stay in one place. Quit iStats, drag it to Applications, then open it from there."
            alert.addButton(withTitle: "Quit and Open Applications")
            alert.addButton(withTitle: "Not Now")
            alert.showsSuppressionButton = true
            NSApp.activate(ignoringOtherApps: true)
            let response = alert.runModal()
            if alert.suppressionButton?.state == .on {
                PreferencesStore.shared.hidesMoveToApplicationsHint = true
            }
            if response == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true))
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - Notifications

    private static let updateNotificationIdentifier = "iStats.update"

    /// Only for users who already allowed notifications. Everyone sees the dot and the menu item.
    private func announce(_ update: AvailableUpdate) {
        guard NotificationManager.shared.isAuthorized else { return }
        Task {
            try? await NotificationManager.shared.postNotification(
                identifier: Self.updateNotificationIdentifier,
                title: "iStats \(update.version.description) is available",
                body: "Click to see what is new and install it.",
                sound: nil
            )
        }
    }

    private func openNotification(_ identifier: String) {
        if identifier == Self.updateNotificationIdentifier {
            PreferencesWindowController.shared.show(section: .about)
        } else if let category = AlertCoordinator.AlertType.category(forNotification: identifier) {
            menuBarController?.revealPanel(for: category)
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        PreferencesWindowController.shared.showPreferences()
        return true
    }
}

