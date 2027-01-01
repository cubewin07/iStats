import SwiftUI
import AppKit
import iStatsCore

/// General: startup behavior, sampling cadence and energy, display units, reset.
struct GeneralSettingsPage: View {
    @ObservedObject var store: PreferencesStore
    @ObservedObject var coordinator: MetricsCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var launchManager = LaunchAtLoginManager.shared

    @State private var isShowingResetConfirmation = false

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

                Toggle("Check for updates automatically", isOn: $store.automaticallyChecksForUpdates)
                    .accessibilityLabel("Check for iStats updates automatically")
            }

            SwiftUI.Section {
                Toggle("Pause monitoring", isOn: $store.isSamplingPaused)
                    .accessibilityLabel("Pause monitoring")

                Toggle("Pause in Low Power Mode", isOn: $store.autoPauseOnLowPowerMode)
                    .accessibilityLabel("Pause monitoring in Low Power Mode")

                Picker("Refresh every", selection: $store.refreshInterval) {
                    ForEach(intervalOptions, id: \.self) { interval in
                        Text(intervalLabel(interval)).tag(interval)
                    }
                }
                .disabled(store.isSamplingPaused)
            } header: {
                Text("Monitoring")
            } footer: {
                Text(samplingFooter)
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
                LabeledContent("Motion and transparency") {
                    Button("Open Accessibility Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?Seeing_Display") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            } footer: {
                Text(reduceMotion
                    ? "Reduce Motion is on, so charts and fans do not animate."
                    : "iStats follows Reduce Motion, Reduce Transparency and Increase Contrast from macOS.")
            }

            SwiftUI.Section {
                Button("Reset All Settings…", role: .destructive) {
                    isShowingResetConfirmation = true
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { launchManager.refreshStatus() }
        // The user may be coming back from approving the login item in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchManager.refreshStatus()
        }
        .confirmationDialog(
            "Reset all settings to their defaults?",
            isPresented: $isShowingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset Settings", role: .destructive) { resetAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This restores the default refresh interval and units, resets the menu bar items, and turns alerts off.")
        }
    }

    private var samplingFooter: String {
        Self.samplingFooter(
            isPaused: store.isSamplingPaused,
            isLowPowerModeActive: coordinator.isLowPowerModeActive,
            pausesInLowPowerMode: store.autoPauseOnLowPowerMode
        )
    }

    static func samplingFooter(isPaused: Bool, isLowPowerModeActive: Bool, pausesInLowPowerMode: Bool) -> String {
        if isPaused {
            return "Monitoring is paused. The menu bar shows one small icon until you resume."
        }
        // Low Power Mode paused monitoring when it turned on, so running now means the user resumed it.
        if isLowPowerModeActive && pausesInLowPowerMode {
            return "You resumed monitoring in Low Power Mode. It pauses again the next time Low Power Mode turns on."
        }
        return "A shorter interval shows changes sooner and uses more energy. While every panel is closed, temperature, fans and battery refresh every 6 seconds or slower. While the display is asleep, everything refreshes every 30 seconds or slower."
    }

    private func resetAll() {
        store.resetToDefaults()
        DockIconManager.shared.setDockIconVisible(store.showDockIcon)
        LaunchAtLoginManager.shared.setLaunchAtLogin(enabled: store.launchAtLogin)
    }
}
