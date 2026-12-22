import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

@MainActor
final class WelcomeFlowTests: XCTestCase {

    private func makeContext() -> (UserDefaults, PreferencesStore, MetricsCoordinator, String) {
        let suiteName = "test.istats.welcome.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let prefs = PreferencesStore(userDefaults: defaults)
        let coord = MetricsCoordinator(preferencesStore: prefs)
        return (defaults, prefs, coord, suiteName)
    }

    private func cleanup(window: WelcomeWindow? = nil, defaults: UserDefaults, suiteName: String) {
        window?.close()
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - Preset Application & Skip

    func testApplyingPresetsWritesMenuBarItemsAndOnboardingFlag() {
        for preset in MenuBarPreset.allCases {
            for (hasBattery, hasFans) in [(true, true), (false, true), (true, false), (false, false)] {
                let (defaults, prefs, coord, suiteName) = makeContext()
                defer { cleanup(defaults: defaults, suiteName: suiteName) }

                XCTAssertFalse(prefs.hasCompletedOnboarding)
                var launchCalls: [Bool] = []
                var completed = false

                let model = WelcomeFlowModel(
                    store: prefs,
                    coordinator: coord,
                    hasBattery: hasBattery,
                    hasFans: hasFans,
                    applyLaunchAtLogin: { enabled in
                        launchCalls.append(enabled)
                        return true
                    },
                    onComplete: { completed = true }
                )

                model.selectedPreset = preset
                model.applyAndFinish()

                XCTAssertTrue(completed)
                XCTAssertTrue(prefs.hasCompletedOnboarding)
                XCTAssertEqual(prefs.menuBarItems, preset.configs(hasBattery: hasBattery, hasFans: hasFans))
                XCTAssertEqual(prefs.menuBarIsQuiet, preset == .quiet)
                XCTAssertTrue(launchCalls.isEmpty, "Launch at login must never be enabled silently during preset apply")
                XCTAssertFalse(prefs.launchAtLogin)
            }
        }
    }

    // MARK: - Launch Visibility, Migration & Replay

    func testWelcomeShownOnceForFreshUserAndSkippedForMigratedUser() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        let center = NotificationCenter()
        let welcome = WelcomeWindow(store: prefs, coordinator: coord, notificationCenter: center)
        defer { cleanup(window: welcome, defaults: defaults, suiteName: suiteName) }

        XCTAssertFalse(prefs.hasCompletedOnboarding)
        XCTAssertTrue(WelcomeWindow.shouldShowOnLaunch(store: prefs))

        welcome.showIfNeeded()
        XCTAssertTrue(welcome.isPresented)
        XCTAssertNotNil(welcome.window)

        // Completing onboarding closes the window and prevents showing again on next launch.
        welcome.activeModel?.applyAndFinish()
        XCTAssertFalse(welcome.isPresented)
        XCTAssertTrue(prefs.hasCompletedOnboarding)
        XCTAssertFalse(WelcomeWindow.shouldShowOnLaunch(store: prefs))

        welcome.showIfNeeded()
        XCTAssertFalse(welcome.isPresented, "WelcomeWindow must not reopen automatically once completed")

        // Migrated existing users start with hasCompletedOnboarding == true and never see it unprompted.
        let migratedSuite = "test.istats.migrated.\(UUID().uuidString)"
        let migratedDefaults = UserDefaults(suiteName: migratedSuite)!
        migratedDefaults.removePersistentDomain(forName: migratedSuite)
        defer { migratedDefaults.removePersistentDomain(forName: migratedSuite) }

        migratedDefaults.set(2.0, forKey: PreferencesStore.Keys.refreshInterval)
        let migratedPrefs = PreferencesStore(userDefaults: migratedDefaults)
        XCTAssertTrue(migratedPrefs.hasCompletedOnboarding)

        let migratedWelcome = WelcomeWindow(store: migratedPrefs, coordinator: coord, notificationCenter: NotificationCenter())
        defer { migratedWelcome.close() }
        XCTAssertFalse(WelcomeWindow.shouldShowOnLaunch(store: migratedPrefs))
        migratedWelcome.showIfNeeded()
        XCTAssertFalse(migratedWelcome.isPresented)
    }

    func testShowWelcomeAgainNotificationReopensAndClosePreservesCustomConfig() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        let customItems = [MenuBarItemConfig(category: .gpu, style: .gauge)]
        prefs.menuBarItems = customItems
        prefs.hasCompletedOnboarding = true

        let center = NotificationCenter()
        let welcome = WelcomeWindow(store: prefs, coordinator: coord, notificationCenter: center)
        defer { cleanup(window: welcome, defaults: defaults, suiteName: suiteName) }

        XCTAssertFalse(welcome.isPresented)
        center.post(name: SettingsSection.showWelcomeNotificationName, object: nil)
        XCTAssertTrue(welcome.isPresented, "About Settings 'Show Welcome Again' notification must open WelcomeWindow")

        welcome.activeModel?.applyAndFinish()
        XCTAssertFalse(welcome.isPresented)
        XCTAssertEqual(prefs.menuBarItems, customItems, "Seeing Welcome again must not replace widgets unless a style is picked")
    }

    // MARK: - Launch at login

    func testLaunchAtLoginRequiresTheUsersOwnClick() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        defer { cleanup(defaults: defaults, suiteName: suiteName) }

        var launchCalls: [Bool] = []
        let model = WelcomeFlowModel(store: prefs, coordinator: coord, applyLaunchAtLogin: { enabled in
            launchCalls.append(enabled)
            return true
        })
        XCTAssertFalse(model.launchAtLogin)
        XCTAssertTrue(launchCalls.isEmpty)

        model.setLaunchAtLoginByUser(true)
        model.setLaunchAtLoginByUser(false)
        XCTAssertEqual(launchCalls, [true, false])
        XCTAssertFalse(prefs.launchAtLogin)
    }

    func testClosingTheWindowLeavesAQuietMenuBar() {
        let (defaults, prefs, coord, suiteName) = makeContext()
        let welcome = WelcomeWindow(store: prefs, coordinator: coord, notificationCenter: NotificationCenter())
        defer { cleanup(window: welcome, defaults: defaults, suiteName: suiteName) }
        welcome.show()
        welcome.activeModel?.selectedPreset = .everything
        welcome.close()
        XCTAssertTrue(prefs.hasCompletedOnboarding)
        XCTAssertTrue(prefs.menuBarIsQuiet)
        XCTAssertFalse(prefs.launchAtLogin)
    }

    // MARK: - Debug Scratch Defaults

    func testScratchDefaultsLaunchArgumentDetectionAndIsolation() {
        #if DEBUG
        XCTAssertTrue(PreferencesStore.shouldUseScratchDefaults(arguments: ["iStats", "-iStatsUseScratchDefaults", "YES"]))
        XCTAssertTrue(PreferencesStore.shouldUseScratchDefaults(arguments: ["iStats", "-iStatsUseScratchDefaults", "yes"]))
        XCTAssertTrue(PreferencesStore.shouldUseScratchDefaults(arguments: ["iStats", "-iStatsUseScratchDefaults=YES"]))
        XCTAssertFalse(PreferencesStore.shouldUseScratchDefaults(arguments: ["iStats", "-iStatsUseScratchDefaults", "NO"]))
        XCTAssertFalse(PreferencesStore.shouldUseScratchDefaults(arguments: ["iStats"]))

        let scratchSuite = "test.istats.scratch.arg.\(UUID().uuidString)"
        let scratch = PreferencesStore.makeScratchDefaults(suiteName: scratchSuite)
        defer { scratch.removePersistentDomain(forName: scratchSuite) }
        let scratchStore = PreferencesStore(userDefaults: scratch)
        XCTAssertFalse(scratchStore.hasCompletedOnboarding, "Scratch defaults must start fresh as a non-onboarded user")
        #endif
    }

    // MARK: - Views & Glossary Coverage

    func testGlossarySheetRendersForAllDestinationsAndTerms() {
        for term in MetricGlossary.requiredKeys {
            let entry = MetricGlossary.entry(for: term)
            XCTAssertFalse(entry.title.isEmpty)
        }

        let destinations: [PanelDestination] = [.overview] + MetricCategory.allCases.map { .category($0) }
        for destination in destinations {
            let sheet = GlossarySheetView(destination: destination, onDismiss: {})
            let hosting = NSHostingView(rootView: sheet)
            hosting.frame = CGRect(x: 0, y: 0, width: 336, height: 380)
            hosting.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 200)
            XCTAssertGreaterThan(hosting.fittingSize.height, 200)
        }
    }
}
