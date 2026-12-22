import SwiftUI
import AppKit
import iStatsCore

/// About: app icon and version, updates, privacy statement, links, acknowledgements, and support tools.
struct AboutSettingsPage: View {
    @ObservedObject var coordinator: MetricsCoordinator
    @ObservedObject var updateManager: UpdateManager

    @State private var didCopyDiagnostics = false
    @State private var releaseNotesUpdate: AvailableUpdate?

    init(coordinator: MetricsCoordinator, updateManager: UpdateManager = .shared) {
        self.coordinator = coordinator
        self.updateManager = updateManager
    }

    static let repositoryURL = URL(string: "https://github.com/cubewin07/iStats")!
    static let issuesURL = URL(string: "https://github.com/cubewin07/iStats/issues")!

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(version) (\(build))"
    }

    private var appIcon: NSImage {
        NSApp?.applicationIconImage ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
    }

    var body: some View {
        Form {
            SwiftUI.Section {
                HStack(spacing: 16) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .frame(width: 64, height: 64)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("iStats")
                            .font(.title2.weight(.bold))
                        Text(versionText)
                            .foregroundStyle(.secondary)
                        Text("A native macOS system monitor for the menu bar.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }

            SwiftUI.Section {
                updatesContent
            } header: {
                Text("Updates")
            }

            SwiftUI.Section {
                Text("Readings stay in memory while iStats runs. They are never written to disk or sent anywhere. Only your settings are saved.")
                Text("iStats goes online for two things: asking GitHub for updates, which you can turn off in General, and opening an empty connection to 1.1.1.1 or 8.8.8.8 to check that you are online and measure latency.")
                    .foregroundStyle(.secondary)
            } header: {
                Text("Privacy")
            }

            SwiftUI.Section("Links") {
                Link("Source code on GitHub", destination: Self.repositoryURL)
                Link("Report an issue", destination: Self.issuesURL)
            }

            SwiftUI.Section {
                Text("Inspired by iStat Menus from Bjango. Built with SwiftUI and AppKit using only Apple frameworks and SF Symbols.")
            } header: {
                Text("Acknowledgements")
            }

            SwiftUI.Section {
                LabeledContent("Diagnostics") {
                    HStack(spacing: 8) {
                        if didCopyDiagnostics {
                            Text("Copied")
                                .foregroundStyle(.secondary)
                        }
                        Button("Copy Diagnostics") { copyDiagnostics() }
                    }
                }

                LabeledContent("Welcome") {
                    Button("Show Welcome Again") {
                        NotificationCenter.default.post(name: SettingsSection.showWelcomeNotificationName, object: nil)
                    }
                }
            } header: {
                Text("Support")
            } footer: {
                Text("Diagnostics list your Mac model, macOS version, and which sensors are available. They never include metric values.")
            }
        }
        .formStyle(.grouped)
        .sheet(item: Binding(
            get: { releaseNotesUpdate.map(IdentifiableUpdate.init) },
            set: { if $0 == nil { releaseNotesUpdate = nil } }
        )) { item in
            ReleaseNotesSheet(update: item.update)
        }
    }

    @ViewBuilder
    private var updatesContent: some View {
        switch updateManager.state {
        case .idle:
            LabeledContent("Software Update") {
                Button("Check for Updates…") {
                    Task { await updateManager.checkForUpdates(isAutomatic: false) }
                }
            }

        case .checking:
            LabeledContent("Software Update") {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking for updates…")
                        .foregroundStyle(.secondary)
                }
            }

        case .upToDate(let checkedAt):
            LabeledContent {
                Button("Check for Updates…") {
                    Task { await updateManager.checkForUpdates(isAutomatic: false) }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("iStats is up to date")
                    Text("Last checked \(checkedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .available(let update):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Version \(update.version.description) is available")
                            .fontWeight(.medium)
                        if let date = update.publishedAt.flatMap({ try? Date($0, strategy: .iso8601) }) {
                            Text("Released \(date.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Download Update") {
                        Task { await updateManager.downloadAndStage(update) }
                    }
                    .buttonStyle(.borderedProminent)
                }

                HStack(spacing: 12) {
                    Button("Release Notes…") {
                        releaseNotesUpdate = update
                    }
                    .buttonStyle(.link)

                    Button("Skip This Version") {
                        updateManager.skipVersion(update.version)
                    }
                    .buttonStyle(.link)
                }
            }

        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Downloading update…")
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                ProgressView(value: progress, total: 1.0)
            }

        case .verifying:
            LabeledContent("Software Update") {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Verifying archive and signature…")
                        .foregroundStyle(.secondary)
                }
            }

        case .readyToInstall(let update, _):
            LabeledContent {
                Button("Install & Relaunch") {
                    Task { await updateManager.installStagedUpdate() }
                }
                .buttonStyle(.borderedProminent)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version \(update.version.description) is ready to install")
                    Text("iStats will quit briefly and relaunch automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .needsManualInstall(let stagedAppURL):
            LabeledContent {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([stagedAppURL])
                }
                .buttonStyle(.borderedProminent)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Install this update by hand")
                    Text("iStats cannot replace itself where it is now. Quit it, then drag the updated app to Applications.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .failed(let message):
            LabeledContent {
                Button("Try Again") {
                    Task { await updateManager.checkForUpdates(isAutomatic: false) }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Update check failed")
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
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
}

private struct IdentifiableUpdate: Identifiable {
    let update: AvailableUpdate
    var id: String { update.tagName }
}

private struct ReleaseNotesSheet: View {
    let update: AvailableUpdate
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(update.releaseName)
                        .font(.title3.weight(.semibold))
                    Text("Version \(update.version.description)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Link("View on GitHub", destination: update.releaseURL)
            }

            Divider()

            ScrollView {
                Text(update.releaseNotes.isEmpty ? "No release notes provided." : update.releaseNotes)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 460, height: 340)
    }
}
