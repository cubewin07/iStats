import AppKit
import iStatsCore

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public private(set) var menuBarController: MenuBarController?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Enforce activation policy according to settings (default: .accessory via LSUIElement).
        DockIconManager.shared.applyCurrentPolicy()

        // Sync LaunchAtLogin registration if configured
        if PreferencesStore.shared.launchAtLogin {
            LaunchAtLoginManager.shared.setLaunchAtLogin(enabled: true)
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
            UpdateManager.shared.checkForUpdatesInBackgroundIfDue()
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        PreferencesWindowController.shared.showPreferences()
        return true
    }
}

