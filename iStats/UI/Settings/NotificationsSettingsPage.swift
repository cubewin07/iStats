import SwiftUI
import AppKit
import UserNotifications
import iStatsCore

/// Notifications: the alerts master switch (your preference, separate from the macOS permission),
/// a banner when macOS blocks notifications, the default cooldown, a test alert, all `AlertRule`s,
/// and the latest alerts.
struct NotificationsSettingsPage: View {
    @ObservedObject var store: PreferencesStore
    /// Not observed: only the rows that show readings or alerts follow it.
    let coordinator: MetricsCoordinator
    @ObservedObject private var notificationManager = NotificationManager.shared

    private var status: UNAuthorizationStatus { notificationManager.authorizationStatus }

    /// Nil when the alerts have different delays.
    private var sharedCooldown: Binding<TimeInterval?> {
        Binding(
            get: {
                let delays = Set(store.alertRules.map(\.cooldownSeconds))
                return delays.count == 1 ? delays.first : nil
            },
            set: { if let newValue = $0 { store.defaultAlertCooldownSeconds = newValue } }
        )
    }

    var body: some View {
        Form {
            if status == .denied {
                SwiftUI.Section {
                    permissionBanner(
                        message: "macOS is blocking notifications from iStats, so alerts only show in the panel.",
                        buttonTitle: "Open System Settings"
                    ) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            } else if status == .notDetermined {
                SwiftUI.Section {
                    permissionBanner(
                        message: "iStats needs permission to show banners. Until then, alerts only show in the panel.",
                        buttonTitle: "Allow Notifications"
                    ) {
                        Task { await notificationManager.requestAuthorization() }
                    }
                }
            }

            SwiftUI.Section {
                Toggle("Show alerts", isOn: Binding(
                    get: { store.notificationsEnabled },
                    set: { newValue in
                        store.notificationsEnabled = newValue
                        if newValue { notificationManager.requestAuthorizationIfNeeded() }
                    }
                ))
                .accessibilityLabel("Show alerts")

                Picker("Repeat no sooner than", selection: sharedCooldown) {
                    if sharedCooldown.wrappedValue == nil {
                        Text("Different for each alert").tag(TimeInterval?.none)
                    }
                    ForEach(AlertCooldownChoices.including(sharedCooldown.wrappedValue), id: \.seconds) { option in
                        Text(option.label).tag(Optional(option.seconds))
                    }
                }
                .disabled(!store.notificationsEnabled)

                LabeledContent("Test") {
                    Button("Send Test Alert") {
                        Task { await AlertCoordinator.shared.sendTestNotification() }
                    }
                    .disabled(!notificationManager.isAuthorized)
                }
            } header: {
                Text("Alerts")
            } footer: {
                Text("The same banner waits at least this long before it appears again. The panel shows a problem for as long as it lasts.")
            }

            SwiftUI.Section("Tell Me About") {
                AlertsSettingsView(store: store, coordinator: coordinator, embedded: true)
            }

            RecentAlertsSection(coordinator: coordinator)
        }
        .formStyle(.grouped)
        .task { await notificationManager.refreshAuthorizationStatus() }
    }

    private func permissionBanner(
        message: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(message)
                .font(.callout)
            Spacer()
            Button(buttonTitle, action: action)
        }
        .accessibilityElement(children: .contain)
    }
}

/// The latest alerts since iStats opened, newest first. Hidden until there is one.
private struct RecentAlertsSection: View {
    @ObservedObject var coordinator: MetricsCoordinator

    private static let limit = 8

    var body: some View {
        let log = coordinator.alertLog
        if !log.records.isEmpty {
            SwiftUI.Section {
                ForEach(log.records.prefix(Self.limit)) { record in
                    row(record)
                }
            } header: {
                HStack {
                    Text("Recent")
                    Spacer()
                    Button("Clear") { coordinator.clearEndedAlerts() }
                        .controlSize(.small)
                        .disabled(log.ended.isEmpty)
                }
            } footer: {
                Text("Kept only until iStats quits.")
            }
        }
    }

    private func row(_ record: AlertRecord) -> some View {
        HStack(spacing: Instrument.Space.m) {
            SettingsBadge(category: record.kind.category)
            VStack(alignment: .leading, spacing: 1) {
                Text(record.kind.title)
                    .font(.body.weight(.medium))
                Text(record.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(record.since, format: Calendar.current.isDateInToday(record.since)
                    ? .dateTime.hour().minute()
                    : .dateTime.weekday().hour().minute())
                    .monospacedDigit()
                Text(record.isActive ? "Still going on" : record.lengthText.map { "Lasted \($0)" } ?? "Over")
                    .font(.caption)
            }
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
