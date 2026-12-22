import SwiftUI
import AppKit
import iStatsCore

/// General: startup, what is monitored, units, app history, updates and the app itself.
struct GeneralPage: View {
    @ObservedObject var store: PreferencesStore
    @ObservedObject var coordinator: MetricsCoordinator
    var updateManager: UpdateManager = .shared
    @ObservedObject private var launchManager = LaunchAtLoginManager.shared

    @State private var isShowingResetConfirmation = false
    @State private var didCopyDiagnostics = false
    @State private var didClearHistory = false

    static let repositoryURL = URL(string: "https://github.com/cubewin07/iStats")!
    static let issuesURL = URL(string: "https://github.com/cubewin07/iStats/issues")!

    private static let presetIntervals: [TimeInterval] = [0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]

    /// Presets plus the stored value, so a value set elsewhere is never silently replaced.
    private var intervalOptions: [TimeInterval] {
        var options = Self.presetIntervals
        if !options.contains(store.refreshInterval) {
            options.append(store.refreshInterval)
        }
        return options.sorted()
    }

    private func intervalLabel(_ interval: TimeInterval) -> String {
        interval < 1.0 ? String(format: "%.1f seconds", interval) : "\(Int(interval)) seconds"
    }

    var body: some View {
        Form {
            SwiftUI.Section("Startup") {
                Toggle("Open at login", isOn: $store.launchAtLogin)
                    .accessibilityLabel("Open iStats at login")
                    .onChange(of: store.launchAtLogin) { newValue in
                        LaunchAtLoginManager.shared.setLaunchAtLogin(enabled: newValue)
                    }

                if launchManager.status == .requiresApproval {
                    LabeledContent("macOS needs your approval") {
                        Button("Approve in System Settings…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }

                Toggle("Show icon in the Dock", isOn: $store.showDockIcon)
                    .accessibilityLabel("Show iStats icon in the Dock")
                    .onChange(of: store.showDockIcon) { newValue in
                        DockIconManager.shared.setDockIconVisible(newValue)
                    }
            }

            SwiftUI.Section {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: Instrument.Space.m) {
                    ForEach(LaneModel.categories(enabled: Set(MetricCategory.allCases), hasBattery: hasBattery, hasSystemPower: true)) { category in
                        Toggle(LaneModel.title(for: category, hasBattery: hasBattery), isOn: isMonitored(category))
                            .toggleStyle(.checkbox)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } header: {
                Text("Monitor")
            } footer: {
                Text("Anything turned off is not read at all, and disappears from the popover and the menu bar.")
            }

            SwiftUI.Section {
                Picker("Refresh every", selection: $store.refreshInterval) {
                    ForEach(intervalOptions, id: \.self) { interval in
                        Text(intervalLabel(interval)).tag(interval)
                    }
                }
                .disabled(store.isSamplingPaused)
                Toggle("Pause", isOn: $store.isSamplingPaused)
                Toggle("Pause in Low Power Mode", isOn: $store.autoPauseOnLowPowerMode)
            } header: {
                Text("Readings")
            } footer: {
                if let pauseNote { Text(pauseNote) }
            }

            SwiftUI.Section("Units") {
                Picker("Temperature", selection: $store.temperatureUnit) {
                    Text("°C").tag(Units.TemperatureUnit.celsius)
                    Text("°F").tag(Units.TemperatureUnit.fahrenheit)
                }
                .pickerStyle(.segmented)

                Picker("Network rate", selection: $store.networkUnit) {
                    Text("MB/s").tag(Units.NetworkUnit.bytesPerSecond)
                    Text("Mbps").tag(Units.NetworkUnit.bitsPerSecond)
                }
                .pickerStyle(.segmented)

                Picker("Storage sizes", selection: $store.byteUnitStandard) {
                    Text("Binary (1024)").tag(Units.ByteUnitStandard.iec)
                    Text("Decimal (1000)").tag(Units.ByteUnitStandard.si)
                }
                .pickerStyle(.segmented)
            }

            SwiftUI.Section {
                Toggle("Remember which apps were busy", isOn: $store.recordsAppHistory)
                LabeledContent("Recorded so far") {
                    Button(didClearHistory ? "Cleared" : "Clear App History") {
                        coordinator.clearAppHistory()
                        didClearHistory = true
                    }
                    .disabled(didClearHistory)
                }
            } header: {
                Text("History")
            } footer: {
                Text("Up to 24 hours, kept only in memory. Quitting iStats erases it. Nothing is saved to disk or sent anywhere.")
            }

            SwiftUI.Section("About") {
                LabeledContent {
                    HStack(spacing: Instrument.Space.l) {
                        Link("Source Code", destination: Self.repositoryURL)
                        Link("Report an Issue", destination: Self.issuesURL)
                    }
                } label: {
                    Text("iStats")
                    Text(versionText)
                }
                UpdateRow(updateManager: updateManager)
                Toggle("Check for updates automatically", isOn: $store.automaticallyChecksForUpdates)
                LabeledContent {
                    Button(didCopyDiagnostics ? "Copied" : "Copy Diagnostics") { copyDiagnostics() }
                } label: {
                    Text("Diagnostics")
                    Text("Mac model, macOS version and available sensors. No readings.")
                }
            }

            SwiftUI.Section {
                HStack {
                    Button("Show Welcome Again") {
                        NotificationCenter.default.post(name: SettingsSection.showWelcomeNotificationName, object: nil)
                    }
                    Spacer()
                    Button("Reset All Settings…", role: .destructive) { isShowingResetConfirmation = true }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Reset all settings to their defaults?",
            isPresented: $isShowingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset Settings", role: .destructive) { resetAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your menu bar widgets, units and alert rules go back to how they were when you installed iStats.")
        }
    }

    private var hasBattery: Bool { coordinator.latestPower?.value.hasBattery ?? true }

    /// Heat covers the sensors and the fans.
    private func isMonitored(_ category: MetricCategory) -> Binding<Bool> {
        Binding(
            get: { store.isCategoryEnabled(category) },
            set: { isOn in
                store.setCategory(category, isEnabled: isOn)
                if category == .thermal { store.setCategory(.fan, isEnabled: isOn) }
            }
        )
    }

    private var pauseNote: String? {
        if store.isSamplingPaused { return "Paused. The menu bar shows a plain icon until you resume." }
        if coordinator.isLowPowerModeActive && store.autoPauseOnLowPowerMode {
            return "Low Power Mode is on, so readings are paused until it turns off."
        }
        return nil
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(version) (\(build))"
    }

    /// Reads the Mac model off the main thread, then copies the report.
    private func copyDiagnostics() {
        let availability = coordinator.categoryAvailability
        Task {
            let text = await Task.detached(priority: .utility) {
                DiagnosticsReport.current(availability: availability).render()
            }.value
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            didCopyDiagnostics = true
        }
    }

    private func resetAll() {
        store.resetToDefaults()
        DockIconManager.shared.setDockIconVisible(store.showDockIcon)
        LaunchAtLoginManager.shared.setLaunchAtLogin(enabled: store.launchAtLogin)
    }
}
